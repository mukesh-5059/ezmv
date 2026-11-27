import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/cast_carousel.dart';
import '../widgets/stream_selector_bottom_sheet.dart';
import 'player_screen.dart';

class DetailsScreen extends StatefulWidget {
  final String imdbId;
  final String mediaType;
  final int? tmdbId;
  final MovieSummary? movie;

  DetailsScreen({
    super.key,
    String? imdbId,
    String? mediaType,
    int? tmdbId,
    MovieSummary? movie,
  })  : imdbId = imdbId ?? movie?.imdbId ?? '',
        mediaType = mediaType ?? movie?.mediaType ?? 'movie',
        tmdbId = tmdbId ?? movie?.tmdbId,
        movie = movie;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  MovieDetails? _details;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isOverviewExpanded = false;

  // TV Series State
  int _selectedSeasonNumber = 1;
  TvSeason? _currentSeasonData;
  bool _isLoadingSeason = false;
  int _savedProgressSeconds = 0;
  bool _isWatchlisted = false;
  bool _isMovieCompleted = false;

  bool get _isTv => widget.mediaType == 'tv' || (_details?.isTv ?? false);

  String get _effectiveImdbId =>
      (_details?.imdbId.isNotEmpty == true) ? _details!.imdbId : widget.imdbId;

  int? get _effectiveTmdbId =>
      _details?.tmdbId ?? widget.tmdbId ?? widget.movie?.tmdbId;

  @override
  void initState() {
    super.initState();
    _fetchDetails();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final effectiveImdb = _effectiveImdbId;
    final effectiveTmdb = _effectiveTmdbId;

    if (effectiveImdb.isNotEmpty) {
      final isWl = await StorageService.instance.isWatchlisted(effectiveImdb);
      if (mounted) setState(() => _isWatchlisted = isWl);
    }

    final entry = await StorageService.instance.getContinueWatchingEntry(
      effectiveImdb,
      tmdbId: effectiveTmdb,
    );

    final isComp = StorageService.instance.isCompletedSync(effectiveImdb);

    if (mounted) {
      setState(() {
        _savedProgressSeconds = (entry != null && entry.progress < 0.92)
            ? (entry.positionMs ~/ 1000)
            : 0;
        _isMovieCompleted = isComp;
      });
    }
  }

  Future<void> _fetchDetails() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final id = (_effectiveTmdbId != null && _effectiveTmdbId! > 0)
          ? _effectiveTmdbId
          : _effectiveImdbId;

      final details = await ApiClient.instance.getMovieDetails(
        widget.mediaType,
        id,
        initialMovie: widget.movie,
      );

      if (mounted) {
        setState(() {
          _details = details;
          _isLoading = false;
        });

        if (_isTv && details.seasons.isNotEmpty) {
          final firstSeasonNum = details.seasons.first.seasonNumber;
          _loadSeason(firstSeasonNum);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Could not load details: $e';
        });
      }
    }
  }

  Future<void> _loadSeason(int seasonNum) async {
    final tmdb = _effectiveTmdbId;
    if (tmdb == null || tmdb <= 0) return;

    setState(() {
      _selectedSeasonNumber = seasonNum;
      _isLoadingSeason = true;
    });

    try {
      final season = await ApiClient.instance.getTvSeason(tmdb, seasonNum);
      if (mounted) {
        setState(() {
          _currentSeasonData = season;
          _isLoadingSeason = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingSeason = false);
    }
  }

  Future<void> _playMovieStream({int initialSeconds = 0}) async {
    final movieSummary = _details ?? widget.movie;
    if (movieSummary == null) return;

    final selected = await StreamSelectorBottomSheet.show(
      context: context,
      movie: movieSummary,
      title: movieSummary.title,
      mediaType: 'movie',
    );

    if (selected != null && mounted) {
      _launchPlayer(selected, initialSeconds: initialSeconds);
    }
  }

  Future<void> _playEpisode(TvEpisode episode) async {
    final movieSummary = _details ?? widget.movie;
    if (movieSummary == null) return;

    final epTitle = '${movieSummary.title} S${_selectedSeasonNumber}E${episode.episodeNumber}: ${episode.name}';
    final selected = await StreamSelectorBottomSheet.show(
      context: context,
      movie: movieSummary,
      title: epTitle,
      mediaType: 'tv',
      season: _selectedSeasonNumber,
      episode: episode.episodeNumber,
    );

    if (selected != null && mounted) {
      _launchPlayer(
        selected,
        season: _selectedSeasonNumber,
        episode: episode.episodeNumber,
        overrideTitle: epTitle,
      );
    }
  }

  void _launchPlayer(
    StreamSource stream, {
    int? season,
    int? episode,
    String? overrideTitle,
    int initialSeconds = 0,
  }) {
    final movieSummary = _details ?? widget.movie;
    final title = overrideTitle ?? movieSummary?.title ?? 'Playback';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          streamUrl: stream.url,
          headers: stream.headers,
          movieTitle: title,
          imdbId: _effectiveImdbId,
          tmdbId: _effectiveTmdbId,
          mediaType: widget.mediaType,
          season: season,
          episode: episode,
          provider: stream.provider,
          quality: stream.quality,
          initialPositionSeconds: initialSeconds,
          posterPath: movieSummary?.posterPath,
          backdropPath: movieSummary?.backdropPath,
          seasons: _details?.seasons,
          overview: movieSummary?.overview,
          releaseDate: movieSummary?.releaseDate,
          ratingScore: movieSummary?.ratingScore,
          voteCount: movieSummary?.voteCount,
          genres: movieSummary?.genres.map((g) => g.name).toList(),
          originalLanguage: movieSummary?.originalLanguage,
        ),
      ),
    ).then((_) => _loadProgress());
  }

  String _formatTime(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _toggleWatchlist() async {
    final movieSummary = _details ?? widget.movie;
    if (movieSummary == null) return;
    final inList = await StorageService.instance.toggleWatchlist(movieSummary);
    if (mounted) {
      setState(() => _isWatchlisted = inList);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(inList ? 'Added to Watchlist' : 'Removed from Watchlist'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Widget _buildBadge(IconData icon, String label, {Color? iconColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: MobileTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: iconColor ?? Colors.white70),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final movie = _details ?? widget.movie;
    final title = movie?.title ?? 'Details';
    final backdropUrl = movie?.backdropUrl ?? '';
    final posterUrl = movie?.posterUrl ?? '';
    final rating = movie?.ratingScore ?? 0.0;
    final releaseYear = movie?.year ?? '';
    final genres = movie?.genres ?? [];

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // Collapsible Backdrop App Bar
          SliverAppBar(
            expandedHeight: 220,
            pinned: true,
            backgroundColor: MobileTheme.background,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  backdropUrl.isNotEmpty
                      ? Image.network(
                          backdropUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(color: MobileTheme.surfaceElevated),
                        )
                      : Container(color: MobileTheme.surfaceElevated),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          MobileTheme.background.withValues(alpha: 0.6),
                          MobileTheme.background,
                        ],
                        stops: const [0.3, 0.7, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (_isLoading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(color: MobileTheme.accent),
              ),
            )
          else if (_errorMessage != null)
            SliverFillRemaining(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Colors.white38, size: 48),
                    const SizedBox(height: 12),
                    Text(_errorMessage!, style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
                      onPressed: _fetchDetails,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Title, Poster, Metadata
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 85,
                            height: 125,
                            child: posterUrl.isNotEmpty
                                ? Image.network(
                                    posterUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(color: MobileTheme.surfaceElevated),
                                  )
                                : Container(color: MobileTheme.surfaceElevated),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  if (releaseYear.isNotEmpty)
                                    _buildBadge(Icons.calendar_today_rounded, releaseYear),
                                  if (!_isTv && movie?.runtime != null && movie!.runtime! > 0)
                                    _buildBadge(Icons.timer_outlined, '${movie.runtime}m'),
                                  if (_isTv && _details != null && _details!.seasons.isNotEmpty)
                                    _buildBadge(Icons.layers_outlined, '${_details!.seasons.length} Seasons'),
                                  if (rating > 0)
                                    _buildBadge(Icons.star_rounded, rating.toStringAsFixed(1), iconColor: Colors.amber),
                                  if (!_isTv && _isMovieCompleted)
                                    _buildBadge(Icons.check_circle_rounded, 'Watched', iconColor: MobileTheme.accent),
                                ],
                              ),
                              if (genres.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  genres.map((g) => g.name).join(' • '),
                                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Action Buttons (Play / Resume / Watchlist)
                    if (!_isTv) ...[
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: MobileTheme.accent,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.play_arrow_rounded, size: 24),
                                label: Text(
                                  _savedProgressSeconds > 15
                                      ? 'Resume (${_formatTime(_savedProgressSeconds)})'
                                      : 'Watch Now',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                ),
                                onPressed: () => _playMovieStream(initialSeconds: _savedProgressSeconds),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (_savedProgressSeconds > 15) ...[
                            SizedBox(
                              height: 46,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white24),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                ),
                                onPressed: () async {
                                  await StorageService.instance.removeContinueWatching(
                                    _effectiveImdbId,
                                    tmdbId: _effectiveTmdbId,
                                  );
                                  setState(() => _savedProgressSeconds = 0);
                                  _playMovieStream(initialSeconds: 0);
                                },
                                child: const Icon(Icons.replay_rounded, size: 20),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          SizedBox(
                            height: 46,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _isWatchlisted ? MobileTheme.accent : Colors.white70,
                                backgroundColor: _isWatchlisted
                                    ? MobileTheme.accent.withValues(alpha: 0.15)
                                    : MobileTheme.surfaceElevated,
                                side: BorderSide(
                                  color: _isWatchlisted ? MobileTheme.accent : Colors.white24,
                                ),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                              ),
                              onPressed: _toggleWatchlist,
                              child: Icon(
                                _isWatchlisted ? Icons.bookmark_added_rounded : Icons.bookmark_border_rounded,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Overview
                    if (movie?.overview.isNotEmpty ?? false) ...[
                      const SizedBox(height: 16),
                      InkWell(
                        onTap: () => setState(() => _isOverviewExpanded = !_isOverviewExpanded),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              movie!.overview,
                              maxLines: _isOverviewExpanded ? null : 3,
                              overflow: _isOverviewExpanded ? null : TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _isOverviewExpanded ? 'Show less' : 'Read more',
                              style: const TextStyle(
                                color: MobileTheme.accent,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Cast Carousel
                    if (_details?.cast.isNotEmpty ?? false) ...[
                      const SizedBox(height: 16),
                      CastCarousel(cast: _details!.cast),
                    ],

                    // TV Episodes & Seasons
                    if (_isTv && _details != null && _details!.seasons.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Episodes',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: MobileTheme.textPrimary,
                            ),
                          ),
                          DropdownButton<int>(
                            value: _selectedSeasonNumber,
                            dropdownColor: MobileTheme.surfaceElevated,
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                            underline: const SizedBox.shrink(),
                            items: _details!.seasons
                                .map((s) => DropdownMenuItem(
                                      value: s.seasonNumber,
                                      child: Text(s.name.isNotEmpty ? s.name : 'Season ${s.seasonNumber}'),
                                    ))
                                .toList(),
                            onChanged: (val) {
                              if (val != null) _loadSeason(val);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_isLoadingSeason)
                        const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: MobileTheme.accent)))
                      else if (_currentSeasonData != null)
                        ..._currentSeasonData!.episodes.map((ep) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: MobileTheme.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white10),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.all(10),
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: SizedBox(
                                  width: 80,
                                  height: 50,
                                  child: ep.stillUrl.isNotEmpty
                                      ? Image.network(
                                          ep.stillUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => Container(color: Colors.black26),
                                        )
                                      : Container(color: Colors.black26),
                                ),
                              ),
                              title: Text(
                                '${ep.episodeNumber}. ${ep.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                              ),
                              subtitle: ep.overview.isNotEmpty
                                  ? Text(
                                      ep.overview,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                                    )
                                  : null,
                              trailing: const Icon(Icons.play_circle_outline_rounded, color: MobileTheme.accent, size: 24),
                              onTap: () => _playEpisode(ep),
                            ),
                          );
                        }),
                    ],
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
