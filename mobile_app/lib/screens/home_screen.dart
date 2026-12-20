import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/actor_lane.dart';
import '../widgets/movie_lane.dart';
import 'details_screen.dart';
import 'player_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onLibraryChanged;

  const HomeScreen({
    super.key,
    this.onOpenSettings,
    this.onOpenLibrary,
    this.onLibraryChanged,
  });

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  bool _isLoading = true;
  String? _errorMessage;

  List<DashboardMeta> _dashboards = const [
    DashboardMeta(id: 'tamil', title: 'Tamil'),
    DashboardMeta(id: 'english', title: 'English'),
    DashboardMeta(id: 'anime', title: 'Anime'),
  ];
  String _selectedDashboardId = 'tamil';

  Dashboard? _dashboard;
  List<ContinueWatchingEntry> _continueWatching = [];
  Set<String> _watchedKeys = {};
  List<ActorSummary> _actors = [];
  final Set<String> _loadingLaneIds = {};
  int _activeBillboardIndex = 0;
  bool _heroWatchlisted = false;
  Timer? _heroTimer;

  @override
  void initState() {
    super.initState();
    _loadDashboardsMeta();
    _loadDashboardData();
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    super.dispose();
  }

  void refreshLibraryState() {
    _refreshLocalLibrary();
  }

  Future<void> _refreshLocalLibrary() async {
    final cw = await StorageService.instance.getContinueWatching();
    final hist = await StorageService.instance.getLibraryHistory();
    final watched = <String>{};
    for (final h in hist) {
      if (h.state == LibraryMediaState.completed || h.state == LibraryMediaState.caughtUp) {
        watched.add('${h.mediaType}:${h.tmdbId ?? h.imdbId}');
      }
    }
    final heroPool = _heroPool;
    bool heroWl = false;
    if (heroPool.isNotEmpty) {
      final active = heroPool[_activeBillboardIndex % heroPool.length];
      if (active.imdbId.isNotEmpty) {
        heroWl = await StorageService.instance.isWatchlisted(active.imdbId);
      }
    }
    if (mounted) {
      setState(() {
        _continueWatching = cw;
        _watchedKeys = watched;
        _heroWatchlisted = heroWl;
      });
    }
    widget.onLibraryChanged?.call();
  }

  List<MovieSummary> get _heroPool {
    if (_dashboard == null) return const [];
    if (_dashboard!.billboard.isNotEmpty) return _dashboard!.billboard.take(6).toList();
    final firstLane = _dashboard!.lanes.isNotEmpty ? _dashboard!.lanes.first.items : <MovieSummary>[];
    return firstLane.where((m) => m.backdropPath.isNotEmpty).take(6).toList();
  }

  void _restartHeroTimer() {
    _heroTimer?.cancel();
    final pool = _heroPool;
    if (pool.length <= 1) return;
    _heroTimer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted) return;
      _stepHero(1, restartTimer: false);
    });
  }

  Future<void> _stepHero(int delta, {bool restartTimer = true}) async {
    final pool = _heroPool;
    if (pool.length <= 1) return;
    final nextIdx = (_activeBillboardIndex + delta + pool.length) % pool.length;
    setState(() => _activeBillboardIndex = nextIdx);
    if (restartTimer) _restartHeroTimer();
    final active = pool[nextIdx];
    final wl = active.imdbId.isNotEmpty ? await StorageService.instance.isWatchlisted(active.imdbId) : false;
    if (mounted) setState(() => _heroWatchlisted = wl);
  }

  Future<void> _loadDashboardsMeta() async {
    try {
      final metas = await ApiClient.instance.getDashboards();
      if (metas.isNotEmpty && mounted) {
        setState(() => _dashboards = metas);
      }
    } catch (_) {}
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final dashboard = await ApiClient.instance.getDashboard(_selectedDashboardId);
      final actors = _selectedDashboardId == 'tamil' ? await ApiClient.instance.getActors() : <ActorSummary>[];
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
        _actors = actors;
        _isLoading = false;
        _activeBillboardIndex = 0;
      });
      await _refreshLocalLibrary();
      _restartHeroTimer();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Couldn\'t load $_selectedDashboardId catalog: $e';
        });
      }
    }
  }

  Future<void> _loadMoreLane(DashboardLane lane) async {
    if (_loadingLaneIds.contains(lane.id) || !lane.hasMore || lane.nextPage == null) return;
    setState(() => _loadingLaneIds.add(lane.id));

    try {
      final updatedLane = await ApiClient.instance.getLane(_selectedDashboardId, lane.id, page: lane.nextPage!);
      if (mounted) {
        setState(() {
          _loadingLaneIds.remove(lane.id);
          if (updatedLane.items.isNotEmpty) {
            lane.items.addAll(updatedLane.items);
            final idx = _dashboard?.lanes.indexWhere((l) => l.id == lane.id) ?? -1;
            if (idx != -1 && _dashboard != null) {
              _dashboard!.lanes[idx] = DashboardLane(
                id: lane.id,
                title: lane.title,
                items: lane.items,
                page: updatedLane.page,
                totalPages: updatedLane.totalPages,
                totalItems: updatedLane.totalItems,
                hasMore: updatedLane.hasMore,
                nextPage: updatedLane.nextPage,
              );
            }
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingLaneIds.remove(lane.id));
    }
  }

  void _onDashboardSelected(String id) {
    if (_selectedDashboardId == id) return;
    setState(() => _selectedDashboardId = id);
    _loadDashboardData();
  }

  Future<void> _playMovie(MovieSummary movie, {int? season, int? episode, int initialSec = 0}) async {
    final epLabel = (movie.isTv && season != null && episode != null) ? ' S${season}E$episode' : '';
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          movieTitle: '${movie.title}$epLabel',
          imdbId: movie.imdbId,
          tmdbId: movie.tmdbId,
          mediaType: movie.mediaType,
          season: season,
          episode: episode,
          initialPositionSeconds: initialSec,
          posterPath: movie.posterPath,
          backdropPath: movie.backdropPath,
          overview: movie.overview,
          releaseDate: movie.releaseDate,
          ratingScore: movie.ratingScore,
          voteCount: movie.voteCount,
          genres: movie.genres.map((g) => g.name).toList(),
          originalLanguage: movie.originalLanguage,
          runtimeMinutes: movie.runtime,
        ),
      ),
    );
    _refreshLocalLibrary();
  }

  Future<void> _toggleHeroWatchlist(MovieSummary hero) async {
    final next = await StorageService.instance.toggleWatchlist(hero);
    if (mounted) {
      setState(() => _heroWatchlisted = next);
      widget.onLibraryChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(next ? 'Added to Watchlist' : 'Removed from Watchlist'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _openDetails(MovieSummary movie) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailsScreen(movie: movie)),
    ).then((_) => _refreshLocalLibrary());
  }

  String _formatRemaining(int posMs, int durMs) {
    if (durMs <= 0) return 'In progress';
    final leftMin = ((durMs - posMs) / 60000).round().clamp(1, 9999);
    return '${leftMin}m left';
  }

  String _shortDashboardLabel(DashboardMeta meta) {
    final id = meta.id.toLowerCase();
    if (id == 'tamil') return 'Tamil';
    if (id == 'english' || id == 'hollywood') return 'English';
    if (id == 'anime') return 'Anime';
    return meta.title;
  }

  Widget _buildTopHeader(bool isTablet) {
    return Container(
      decoration: const BoxDecoration(
        color: MobileTheme.background,
        border: Border(bottom: BorderSide(color: MobileTheme.borderSubtle)),
      ),
      child: SafeArea(
        bottom: false,
        child: Container(
          height: isTablet ? 64 : 58,
          padding: EdgeInsets.symmetric(horizontal: isTablet ? 24 : 12),
          child: Row(
            children: [
              if (!isTablet) ...[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: MobileTheme.accent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Icon(Icons.movie_rounded, color: Colors.white, size: 17),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: MobileTheme.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: MobileTheme.borderSubtle),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: _dashboards.map((meta) {
                            final active = _selectedDashboardId == meta.id;
                            return GestureDetector(
                              onTap: () => _onDashboardSelected(meta.id),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: EdgeInsets.symmetric(horizontal: isTablet ? 16 : 13, vertical: 7),
                                decoration: BoxDecoration(
                                  color: active ? MobileTheme.accent : Colors.transparent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _shortDashboardLabel(meta),
                                  style: TextStyle(
                                    color: active ? Colors.white : MobileTheme.textSecondary,
                                    fontSize: isTablet ? 13 : 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (!isTablet && widget.onOpenSettings != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: widget.onOpenSettings,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: MobileTheme.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: MobileTheme.borderSubtle),
                    ),
                    child: const Icon(Icons.settings_outlined, color: MobileTheme.textBody, size: 18),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHero(List<MovieSummary> pool, bool isTablet) {
    if (pool.isEmpty) return const SizedBox.shrink();
    final idx = _activeBillboardIndex % pool.length;
    final movie = pool[idx];
    final heroH = isTablet ? 440.0 : 258.0;

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v.abs() < 180) return;
        _stepHero(v < 0 ? 1 : -1);
      },
      child: SizedBox(
        height: heroH,
        child: Container(
          decoration: BoxDecoration(
            color: MobileTheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: MobileTheme.surfaceElevatedHover),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (movie.backdropUrl.isNotEmpty)
                  Image.network(
                    movie.backdropUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(color: MobileTheme.surface),
                  )
                else
                  Container(color: MobileTheme.surface),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        MobileTheme.background,
                        MobileTheme.background.withValues(alpha: 0.7),
                        MobileTheme.background.withValues(alpha: 0.18),
                      ],
                    ),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        MobileTheme.background.withValues(alpha: 0.88),
                        MobileTheme.background.withValues(alpha: 0.36),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(isTablet ? 28 : 16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        movie.title,
                        maxLines: isTablet ? 2 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isTablet ? 34 : 21,
                          fontWeight: FontWeight.w800,
                          height: 1.08,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (movie.ratingScore > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, color: MobileTheme.accent, size: 15),
                                const SizedBox(width: 4),
                                Text(
                                  movie.formattedRating,
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          if (movie.year.isNotEmpty)
                            Text(movie.year, style: const TextStyle(color: MobileTheme.textBody, fontSize: 12.5)),
                          Text(
                            movie.isTv ? 'Series' : 'Movie',
                            style: const TextStyle(color: MobileTheme.textBody, fontSize: 12.5),
                          ),
                          if (movie.runtime != null && movie.runtime! > 0)
                            Text('${movie.runtime}m', style: const TextStyle(color: MobileTheme.textBody, fontSize: 12.5)),
                          if (isTablet)
                            ...movie.genres.take(2).map(
                                  (g) => Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: MobileTheme.surfaceElevated.withValues(alpha: 0.9),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      g.name,
                                      style: const TextStyle(color: MobileTheme.textBody, fontSize: 11.5),
                                    ),
                                  ),
                                ),
                        ],
                      ),
                      if (isTablet && movie.overview.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Text(
                            movie.overview,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: MobileTheme.textBody, fontSize: 13.5, height: 1.4),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (isTablet)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: MobileTheme.accent,
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: () => _playMovie(movie, season: movie.isTv ? 1 : null, episode: movie.isTv ? 1 : null),
                              icon: const Icon(Icons.play_arrow_rounded, size: 20, color: Colors.white),
                              label: Text(
                                movie.isTv ? 'Play S1 E1' : 'Play Now',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.white),
                              ),
                            )
                          else
                            Expanded(
                              child: SizedBox(
                                height: 42,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: MobileTheme.accent,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: () => _playMovie(movie, season: movie.isTv ? 1 : null, episode: movie.isTv ? 1 : null),
                                  icon: const Icon(Icons.play_arrow_rounded, size: 20, color: Colors.white),
                                  label: Text(
                                    movie.isTv ? 'Play S1 E1' : 'Play Now',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          _heroSecondaryBtn(
                            icon: _heroWatchlisted ? Icons.check_rounded : Icons.add_rounded,
                            iconColor: _heroWatchlisted ? MobileTheme.accent : Colors.white,
                            label: isTablet ? (_heroWatchlisted ? 'In Watchlist' : 'Watchlist') : null,
                            onTap: () => _toggleHeroWatchlist(movie),
                          ),
                          const SizedBox(width: 8),
                          _heroSecondaryBtn(
                            icon: Icons.info_outline_rounded,
                            iconColor: MobileTheme.textBody,
                            label: isTablet ? 'Details' : null,
                            onTap: () => _openDetails(movie),
                          ),
                        ],
                      ),
                      if (isTablet && pool.length > 1) ...[
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: List.generate(pool.length, (i) {
                                final active = i == idx;
                                return GestureDetector(
                                  onTap: () => _stepHero(i - idx),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    margin: const EdgeInsets.only(right: 6),
                                    height: 6,
                                    width: active ? 22 : 8,
                                    decoration: BoxDecoration(
                                      color: active ? MobileTheme.accent : MobileTheme.textMuted,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                );
                              }),
                            ),
                            Row(
                              children: [
                                _heroArrowBtn(Icons.chevron_left_rounded, () => _stepHero(-1)),
                                const SizedBox(width: 6),
                                _heroArrowBtn(Icons.chevron_right_rounded, () => _stepHero(1)),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _heroSecondaryBtn({
    required IconData icon,
    required Color iconColor,
    String? label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: label == null ? 42 : 44,
        width: label == null ? 42 : null,
        padding: label == null ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: MobileTheme.surfaceElevated.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: MobileTheme.borderStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: iconColor),
            if (label != null) ...[
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heroArrowBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: MobileTheme.surface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: MobileTheme.surfaceElevatedHover),
        ),
        child: Icon(icon, size: 18, color: MobileTheme.textBody),
      ),
    );
  }

  Widget _buildTabletResumePanel(List<MovieSummary> pool) {
    final activeHero = pool.isNotEmpty ? pool[_activeBillboardIndex % pool.length] : null;
    final resumeCards = _continueWatching.take(4).toList();
    final allItems = (_dashboard?.lanes ?? []).expand((l) => l.items).toList();
    final fallback = <MovieSummary>[];
    final seen = <String>{};
    for (final m in allItems) {
      final id = '${m.mediaType}:${m.tmdbId ?? m.imdbId}';
      if (m.imdbId == activeHero?.imdbId || !seen.add(id)) continue;
      fallback.add(m);
      if (fallback.length >= 4) break;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MobileTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MobileTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                resumeCards.isNotEmpty ? 'Pick Up Watching' : 'New & Popular Picks',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
              ),
              if (resumeCards.isNotEmpty && widget.onOpenLibrary != null)
                TextButton(
                  onPressed: widget.onOpenLibrary,
                  child: Text(
                    'All (${_continueWatching.length})',
                    style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (resumeCards.isNotEmpty)
            ...resumeCards.map((entry) {
              final movie = entry.toMovieSummary();
              final sub = (entry.isTv && entry.season != null && entry.episode != null)
                  ? 'S${entry.season} E${entry.episode} · ${_formatRemaining(entry.positionMs, entry.durationMs)}'
                  : _formatRemaining(entry.positionMs, entry.durationMs);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _resumeRow(
                  movie: movie,
                  subtitle: sub,
                  progress: entry.progress,
                  onPlay: () => _playMovie(
                    movie,
                    season: entry.season,
                    episode: entry.episode,
                    initialSec: entry.positionMs ~/ 1000,
                  ),
                  isResume: true,
                ),
              );
            })
          else
            ...fallback.map((m) {
              final sub = [m.year, m.ratingScore > 0 ? '${m.formattedRating} ★' : ''].where((s) => s.isNotEmpty).join(' · ');
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _resumeRow(
                  movie: m,
                  subtitle: sub,
                  onPlay: () => _playMovie(m, season: m.isTv ? 1 : null, episode: m.isTv ? 1 : null),
                  isResume: false,
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _resumeRow({
    required MovieSummary movie,
    required String subtitle,
    double? progress,
    required VoidCallback onPlay,
    required bool isResume,
  }) {
    final thumb = movie.backdropUrl.isNotEmpty ? movie.backdropUrl : movie.posterUrl;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: MobileTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: isResume ? onPlay : () => _openDetails(movie),
            borderRadius: BorderRadius.circular(8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 98,
                height: 56,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    thumb.isNotEmpty
                        ? Image.network(thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: MobileTheme.rail))
                        : Container(color: MobileTheme.rail),
                    if (progress != null && progress > 0)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: LinearProgressIndicator(
                          value: progress.clamp(0.05, 1.0),
                          backgroundColor: MobileTheme.surfaceElevatedHover,
                          valueColor: const AlwaysStoppedAnimation<Color>(MobileTheme.accent),
                          minHeight: 3,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: () => _openDetails(movie),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    movie.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: onPlay,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isResume ? MobileTheme.accent : MobileTheme.surfaceElevatedHover,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MobileBreakpoints.isTablet(context);

    return Scaffold(
      backgroundColor: MobileTheme.background,
      body: Column(
        children: [
          _buildTopHeader(isTablet),
          Expanded(child: _buildBody(isTablet)),
        ],
      ),
    );
  }

  Widget _buildBody(bool isTablet) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: MobileTheme.accent));
    }
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, color: MobileTheme.textMuted, size: 46),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
                    onPressed: _loadDashboardData,
                    child: const Text('Try Again'),
                  ),
                  if (widget.onOpenSettings != null) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: MobileTheme.borderStrong),
                      ),
                      onPressed: widget.onOpenSettings,
                      child: const Text('Server Settings'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    final lanes = _dashboard?.lanes ?? [];
    final pool = _heroPool;
    final hPad = isTablet ? 24.0 : 14.0;
    final wideTablet = MediaQuery.sizeOf(context).width >= 900;

    return RefreshIndicator(
      color: MobileTheme.accent,
      backgroundColor: MobileTheme.surfaceElevated,
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: EdgeInsets.symmetric(vertical: isTablet ? 20 : 14),
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: wideTablet
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 62, child: _buildHero(pool, true)),
                      const SizedBox(width: 18),
                      Expanded(flex: 38, child: _buildTabletResumePanel(pool)),
                    ],
                  )
                : Column(
                    children: [
                      _buildHero(pool, isTablet),
                      if (isTablet) ...[
                        const SizedBox(height: 16),
                        _buildTabletResumePanel(pool),
                      ],
                    ],
                  ),
          ),
          SizedBox(height: isTablet ? 24 : 18),
          ...lanes.map((lane) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: MovieLane(
                title: lane.title,
                laneId: lane.id,
                dashboardId: _selectedDashboardId,
                movies: lane.items,
                hasMore: lane.hasMore,
                isLoadingMore: _loadingLaneIds.contains(lane.id),
                watchedKeys: _watchedKeys,
                onLoadMore: () => _loadMoreLane(lane),
              ),
            );
          }),
          if (_actors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 16),
              child: ActorLane(title: 'Popular Stars', actors: _actors),
            ),
        ],
      ),
    );
  }
}
