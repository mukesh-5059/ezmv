import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/cast_carousel.dart';
import '../widgets/filter_bottom_sheet.dart';
import 'player_screen.dart';

class DetailsScreen extends StatefulWidget {
  final String imdbId;
  final String mediaType;
  final int? tmdbId;
  final MovieSummary? movie;
  final int? initialSeason;
  final int? initialEpisode;

  DetailsScreen({
    super.key,
    String? imdbId,
    String? mediaType,
    int? tmdbId,
    MovieSummary? movie,
    int? initialSeason,
    int? initialEpisode,
  })  : imdbId = imdbId ?? movie?.imdbId ?? '',
        mediaType = mediaType ?? movie?.mediaType ?? 'movie',
        tmdbId = tmdbId ?? movie?.tmdbId,
        movie = movie,
        initialSeason = initialSeason ?? movie?.seasonNumber,
        initialEpisode = initialEpisode ?? movie?.episodeNumber;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  static const int _chunkSize = 24;
  final GlobalKey _highlightedEpisodeKey = GlobalKey();
  bool _didScrollToInitialEpisode = false;

  MovieDetails? _details;
  MovieSummary? _fallbackMovie;
  bool _isLoading = true;
  bool _isFetchingDetails = false;
  String? _errorMessage;
  bool _synopsisExpanded = false;

  int _selectedSeasonNumber = 1;
  TvSeason? _loadedSeason;
  bool _isLoadingSeason = false;
  int _episodeChunkIndex = 0;

  bool _isWatchlisted = false;
  LibraryHistoryItem? _libraryItem;
  ContinueWatchingEntry? _continueEntry;
  Map<String, EpisodeProgressRecord> _episodeProgress = {};

  bool get _isTv => widget.mediaType == 'tv' || (_details?.isTv ?? false);
  MovieSummary? get _movie => _details ?? widget.movie ?? _fallbackMovie;
  String get _effectiveImdbId {
    if (_details?.imdbId.isNotEmpty == true) return _details!.imdbId;
    if (widget.imdbId.isNotEmpty) return widget.imdbId;
    return _fallbackMovie?.imdbId ?? '';
  }

  int? get _effectiveTmdbId =>
      _details?.tmdbId ?? widget.tmdbId ?? widget.movie?.tmdbId ?? _fallbackMovie?.tmdbId;

  @override
  void initState() {
    super.initState();
    _initScreen();
  }

  Future<void> _initScreen() async {
    await _loadLocalState();
    await _fetchDetails();
  }

  Future<void> _loadLocalState() async {
    final imdb = _effectiveImdbId;
    final tmdb = _effectiveTmdbId;
    if (imdb.isEmpty && (tmdb == null || tmdb <= 0)) return;

    final item = await StorageService.instance.getLibraryItem(
      imdb,
      tmdbId: tmdb,
      mediaType: widget.mediaType,
    );
    final cw = await StorageService.instance.getContinueWatchingEntry(imdb, tmdbId: tmdb);
    final wl = await StorageService.instance.isWatchlisted(imdb, tmdbId: tmdb);
    final epMap = _isTv
        ? await StorageService.instance.getShowEpisodeProgressMap(imdb, tmdbId: tmdb)
        : <String, EpisodeProgressRecord>{};

    if (!mounted) return;
    setState(() {
      _libraryItem = item;
      _continueEntry = cw;
      _isWatchlisted = wl;
      _episodeProgress = epMap;
      if (_fallbackMovie == null && item != null) {
        _fallbackMovie = item.toMovieSummary();
      }
    });
  }

  Future<void> _fetchDetails() async {
    setState(() {
      _isLoading = _movie == null;
      _isFetchingDetails = true;
      _errorMessage = null;
    });

    try {
      final id = (_effectiveTmdbId != null && _effectiveTmdbId! > 0)
          ? _effectiveTmdbId
          : _effectiveImdbId;
      final details = await ApiClient.instance.getMovieDetails(
        widget.mediaType,
        id,
        initialMovie: widget.movie ?? _fallbackMovie,
      );
      if (!mounted) return;

      setState(() {
        _details = details;
        _isLoading = false;
        _isFetchingDetails = false;
        if (_isTv && details.seasons.isNotEmpty) _isLoadingSeason = true;
      });

      if (_isTv) {
        await StorageService.instance.syncSeriesMetadata(details);
        await _loadLocalState();
        if (details.seasons.isNotEmpty) {
          final hasRequestedSeason = widget.initialSeason != null &&
              details.seasons.any((s) => s.seasonNumber == widget.initialSeason);
          final targetSeason = hasRequestedSeason
              ? widget.initialSeason!
              : _resolveActiveTvTarget(details.seasons).season;
          await _loadSeason(
            targetSeason,
            focusEpisode: hasRequestedSeason ? widget.initialEpisode : null,
          );
        }
      } else {
        await _loadLocalState();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isFetchingDetails = false;
        _isLoadingSeason = false;
        if (_movie == null) _errorMessage = 'Could not load details: $e';
      });
    }
  }

  Future<void> _loadSeason(int seasonNum, {int? focusEpisode}) async {
    final tmdb = _effectiveTmdbId;
    if (tmdb == null || tmdb <= 0) {
      if (mounted && _isLoadingSeason) setState(() => _isLoadingSeason = false);
      return;
    }

    setState(() {
      _selectedSeasonNumber = seasonNum;
      _episodeChunkIndex = 0;
      _isLoadingSeason = true;
    });

    try {
      final season = await ApiClient.instance.getTvSeason(tmdb, seasonNum);
      if (!mounted) return;
      var chunkIdx = 0;
      if (focusEpisode != null) {
        final epIdx = season.episodes.indexWhere((e) => e.episodeNumber == focusEpisode);
        if (epIdx >= 0) chunkIdx = epIdx ~/ _chunkSize;
      }
      setState(() {
        _loadedSeason = season;
        _episodeChunkIndex = chunkIdx;
        _isLoadingSeason = false;
      });
      if (focusEpisode != null && !_didScrollToInitialEpisode) {
        _didScrollToInitialEpisode = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _highlightedEpisodeKey.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 300),
              alignment: 0.35,
            );
          }
        });
      }
      if (_details != null) {
        await StorageService.instance.syncSeriesMetadata(_details!, loadedSeason: season);
        await _loadLocalState();
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingSeason = false);
    }
  }

  ({int season, int episode}) _resolveActiveTvTarget([List<SeasonSummary>? seasonsOverride]) {
    final seasons = seasonsOverride ?? _details?.seasons ?? const [];
    final fallbackSeason = seasons.isNotEmpty ? seasons.first.seasonNumber : 1;
    if (widget.initialSeason != null && _selectedSeasonNumber == widget.initialSeason) {
      if (widget.initialEpisode != null) {
        return (season: widget.initialSeason!, episode: widget.initialEpisode!);
      }
      if (_libraryItem?.state == LibraryMediaState.watching &&
          _libraryItem?.activeSeason == widget.initialSeason) {
        return (season: widget.initialSeason!, episode: _libraryItem!.activeEpisode ?? 1);
      }
      return (season: widget.initialSeason!, episode: 1);
    }
    if (_libraryItem?.state == LibraryMediaState.watching && _libraryItem?.activeSeason != null) {
      return (
        season: _libraryItem!.activeSeason!,
        episode: _libraryItem!.activeEpisode ?? 1,
      );
    }
    if (_continueEntry?.season != null && _continueEntry?.episode != null) {
      return (season: _continueEntry!.season!, episode: _continueEntry!.episode!);
    }
    return (season: fallbackSeason, episode: 1);
  }

  String _primaryPlayLabel() {
    if (!_isTv) {
      if ((_continueEntry != null && _continueEntry!.positionMs >= 15000 && _continueEntry!.progress < 0.92) ||
          (_libraryItem?.state == LibraryMediaState.watching && _libraryItem!.activePositionMs >= 15000)) {
        return 'Resume';
      }
      return 'Play Now';
    }
    final t = _resolveActiveTvTarget();
    if (widget.initialSeason != null && _selectedSeasonNumber == widget.initialSeason) {
      if (_libraryItem?.state == LibraryMediaState.watching &&
          _libraryItem?.activeSeason == t.season &&
          _libraryItem?.activeEpisode == t.episode) {
        return _libraryItem!.activePositionMs >= 15000
            ? 'Resume S${t.season} E${t.episode}'
            : 'Up Next S${t.season} E${t.episode}';
      }
      return 'Play S${t.season} E${t.episode}';
    }
    if (_libraryItem?.state == LibraryMediaState.watching && _libraryItem?.activeSeason != null) {
      return _libraryItem!.activePositionMs >= 15000
          ? 'Resume S${t.season} E${t.episode}'
          : 'Up Next S${t.season} E${t.episode}';
    }
    return 'Play S${t.season} E${t.episode}';
  }

  bool get _isMarkedWatched {
    final s = _libraryItem?.state;
    if (_isTv) return s == LibraryMediaState.completed || s == LibraryMediaState.caughtUp;
    return s == LibraryMediaState.completed || StorageService.instance.isCompletedSync(_effectiveImdbId);
  }

  Future<void> _launchPlayback({int? season, int? episode}) async {
    final summary = _movie;
    if (summary == null) return;

    int initialSeconds = 0;
    String title = summary.title;
    if (_isTv && season != null && episode != null) {
      title = '${summary.title} S${season}E$episode';
      final rec = await StorageService.instance.getEpisodeProgress(
        summary.imdbId,
        season: season,
        episode: episode,
        tmdbId: summary.tmdbId,
      );
      if (rec != null && !rec.isCompleted && rec.positionMs >= 15000) {
        initialSeconds = rec.positionMs ~/ 1000;
      }
    } else if (!_isTv) {
      if (_continueEntry != null && _continueEntry!.progress < 0.92 && _continueEntry!.positionMs >= 15000) {
        initialSeconds = _continueEntry!.positionMs ~/ 1000;
      } else if (_libraryItem?.state == LibraryMediaState.watching && _libraryItem!.activePositionMs >= 15000) {
        initialSeconds = _libraryItem!.activePositionMs ~/ 1000;
      }
    }

    if (initialSeconds >= 15 && mounted) {
      final resumeChoice = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: MobileTheme.surfaceElevated,
          title: const Text('Resume Playback?', style: TextStyle(color: Colors.white)),
          content: Text(
            'Continue watching from ${_formatPlaybackTime(initialSeconds)}?',
            style: const TextStyle(color: MobileTheme.textBody),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Start Over', style: TextStyle(color: MobileTheme.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Resume', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (resumeChoice == null) return;
      if (resumeChoice == false) initialSeconds = 0;
    }

    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          movieTitle: title,
          imdbId: _effectiveImdbId,
          tmdbId: _effectiveTmdbId,
          mediaType: _isTv ? 'tv' : 'movie',
          season: season,
          episode: episode,
          initialPositionSeconds: initialSeconds,
          posterPath: summary.posterPath,
          backdropPath: summary.backdropPath,
          seasons: _details?.seasons,
          overview: summary.overview,
          releaseDate: summary.releaseDate,
          ratingScore: summary.ratingScore,
          voteCount: summary.voteCount,
          genres: summary.genres.map((g) => g.name).toList(),
          originalLanguage: summary.originalLanguage,
          runtimeMinutes: summary.runtime,
        ),
      ),
    );
    _loadLocalState();
  }

  Future<void> _toggleWatchlist() async {
    final summary = _movie;
    if (summary == null) return;
    final next = await StorageService.instance.toggleWatchlist(summary);
    if (!mounted) return;
    setState(() => _isWatchlisted = next);
  }

  Future<void> _toggleMediaWatched() async {
    final summary = _movie;
    if (summary == null) return;
    await StorageService.instance.setMediaWatched(
      summary,
      watched: !_isMarkedWatched,
      seasons: _details?.seasons,
      seriesStatus: _details?.status,
      isOngoing: _details?.isOngoing,
    );
    await _loadLocalState();
  }

  Future<void> _toggleEpisodeWatched(TvEpisode ep) async {
    final summary = _movie;
    if (summary == null) return;
    final currentlyWatched = _episodeProgress['$_selectedSeasonNumber:${ep.episodeNumber}']?.isCompleted == true;
    await StorageService.instance.setEpisodeWatched(
      summary,
      season: _selectedSeasonNumber,
      episode: ep.episodeNumber,
      watched: !currentlyWatched,
      seasons: _details?.seasons,
      seriesStatus: _details?.status,
      isOngoing: _details?.isOngoing,
      durationMs: ep.runtime != null && ep.runtime! > 0 ? ep.runtime! * 60000 : null,
    );
    if (!currentlyWatched && _details != null && _loadedSeason != null && _libraryItem == null) {
      await StorageService.instance.syncSeriesMetadata(_details!, loadedSeason: _loadedSeason);
    }
    await _loadLocalState();
  }

  Future<void> _toggleSeasonWatched(bool allWatched) async {
    final summary = _movie;
    final season = _loadedSeason;
    if (summary == null || season == null) return;
    await StorageService.instance.setSeasonWatched(
      summary,
      season: season,
      watched: !allWatched,
      seasons: _details?.seasons,
      seriesStatus: _details?.status,
      isOngoing: _details?.isOngoing,
    );
    await _loadLocalState();
  }

  void _openSeasonPicker(List<SeasonSummary> seasons) {
    FilterBottomSheet.show<void>(
      context: context,
      title: 'Select Season',
      hideFooter: true,
      builder: (ctx, close) => seasons.map((s) {
        final active = s.seasonNumber == _selectedSeasonNumber;
        final label = '${s.seasonNumber}. ${s.name.isNotEmpty ? s.name : 'Season ${s.seasonNumber}'}';
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              close();
              _loadSeason(s.seasonNumber);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(
                color: active ? MobileTheme.accent.withValues(alpha: 0.15) : MobileTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: MobileTheme.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${s.episodeCount} eps',
                    style: const TextStyle(fontSize: 12, color: MobileTheme.textSecondary),
                  ),
                  if (active) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.check_rounded, size: 16, color: MobileTheme.accent),
                  ],
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  String _formatRuntime(int? minutes) {
    if (minutes == null || minutes <= 0) return '';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  String _formatVotes(int count) {
    final s = count.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final revIdx = s.length - i;
      buf.write(s[i]);
      if (revIdx > 1 && revIdx % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final movie = _movie;
    final isTablet = MobileBreakpoints.isTablet(context);
    final sidePad = isTablet ? 36.0 : 14.0;
    final width = MediaQuery.sizeOf(context).width;

    if (movie == null && _isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: MobileTheme.accent)),
      );
    }

    if (movie == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Title details unavailable',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  _errorMessage ?? 'Open this title from Home or Search to load metadata.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
                  child: const Text('Back'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final seasons = _details?.seasons ?? const <SeasonSummary>[];
    final currentSeasonIdx = seasons.indexWhere((s) => s.seasonNumber == _selectedSeasonNumber);
    final releasedEps = _loadedSeason?.episodes.where((e) => !e.isUpcoming).toList() ?? const [];
    final allSeasonWatched = releasedEps.isNotEmpty &&
        releasedEps.every((e) => _episodeProgress['${_loadedSeason!.seasonNumber}:${e.episodeNumber}']?.isCompleted == true);

    final allEps = _loadedSeason?.episodes ?? const <TvEpisode>[];
    final chunks = _episodeChunksFor(_loadedSeason, allEps);
    final safeChunkIdx = _episodeChunkIndex < chunks.length ? _episodeChunkIndex : 0;
    final visibleEps = chunks.isNotEmpty ? chunks[safeChunkIdx] : const <TvEpisode>[];
    final twoColumns = width >= 760;

    return Scaffold(
      backgroundColor: MobileTheme.background,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _buildHeroSection(
              context: context,
              movie: movie,
              isTablet: isTablet,
              sidePad: sidePad,
            ),
          ),
          if (_isTv && _isFetchingDetails && _details == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(sidePad, isTablet ? 28 : 22, sidePad, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Episodes',
                      style: TextStyle(
                        fontSize: isTablet ? 20 : 17,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Loading seasons...',
                          style: TextStyle(fontSize: 13, color: MobileTheme.textSecondary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (_isTv && seasons.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(sidePad, isTablet ? 28 : 22, sidePad, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildEpisodesHeader(seasons, currentSeasonIdx, allSeasonWatched, isTablet),
                    if (seasons.length > 4) ...[
                      const SizedBox(height: 12),
                      _buildSeasonSelectorBar(seasons, currentSeasonIdx, isTablet),
                    ] else if (seasons.length >= 2) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 40,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: seasons.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final s = seasons[idx];
                            final active = s.seasonNumber == _selectedSeasonNumber;
                            return GestureDetector(
                              onTap: () => _loadSeason(s.seasonNumber),
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                decoration: BoxDecoration(
                                  color: active ? MobileTheme.accent : MobileTheme.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
                                ),
                                child: Text(
                                  s.name.isNotEmpty ? s.name : 'Season ${s.seasonNumber}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: active ? Colors.white : MobileTheme.textSecondary,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    if (chunks.length > 1 && !_isLoadingSeason) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: chunks.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (_, idx) {
                            final chunk = chunks[idx];
                            final active = idx == safeChunkIdx;
                            final label = '${chunk.first.episodeNumber}-${chunk.last.episodeNumber}';
                            return GestureDetector(
                              onTap: () => setState(() => _episodeChunkIndex = idx),
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: 11),
                                decoration: BoxDecoration(
                                  color: active ? MobileTheme.accent.withValues(alpha: 0.16) : MobileTheme.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: active ? Colors.white : MobileTheme.textSecondary,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (_isLoadingSeason)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: CircularProgressIndicator(color: MobileTheme.accent)),
                      ),
                  ],
                ),
              ),
            ),
            if (!_isLoadingSeason && visibleEps.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: sidePad),
                sliver: SliverList.builder(
                  itemCount: twoColumns ? (visibleEps.length + 1) ~/ 2 : visibleEps.length,
                  itemBuilder: (_, rowIdx) {
                    if (!twoColumns) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildEpisodeCard(visibleEps[rowIdx], isTablet: isTablet),
                      );
                    }
                    final leftIdx = rowIdx * 2;
                    final rightIdx = leftIdx + 1;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _buildEpisodeCard(visibleEps[leftIdx], isTablet: isTablet)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: rightIdx < visibleEps.length
                                ? _buildEpisodeCard(visibleEps[rightIdx], isTablet: isTablet)
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
          if (_isTv && (_details?.cast.isNotEmpty ?? false))
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(sidePad, 24, sidePad, 0),
                child: CastCarousel(cast: _details!.cast),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 44)),
        ],
      ),
    );
  }

  Widget _buildHeroSection({
    required BuildContext context,
    required MovieSummary movie,
    required bool isTablet,
    required double sidePad,
  }) {
    final topInset = MediaQuery.paddingOf(context).top;
    final runtimeStr = _formatRuntime(movie.runtime);
    final hasPoster = movie.posterUrl.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        border: _isTv ? const Border(bottom: BorderSide(color: MobileTheme.borderSubtle)) : null,
      ),
      child: Stack(
        children: [
          if (movie.backdropUrl.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: isTablet ? null : 288,
              bottom: isTablet ? 0 : null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    movie.backdropUrl,
                    fit: BoxFit.cover,
                    cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round().clamp(480, 1280),
                    errorBuilder: (_, __, ___) => Container(color: MobileTheme.background),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          MobileTheme.background,
                          MobileTheme.background.withValues(alpha: 0.72),
                          MobileTheme.background.withValues(alpha: 0.25),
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
                          MobileTheme.background.withValues(alpha: 0.85),
                          MobileTheme.background.withValues(alpha: 0.4),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(sidePad, topInset + 12, sidePad, isTablet ? 28 : 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: MobileTheme.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: MobileTheme.borderSubtle),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_back_rounded, size: 16, color: MobileTheme.textBody),
                          SizedBox(width: 8),
                          Text('Back', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MobileTheme.textBody)),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(height: isTablet ? 32 : 24),
                if (isTablet)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (hasPoster) ...[
                        _buildPosterImage(
                          movie.posterUrlSized('w342'),
                          fullUrl: movie.posterUrlSized('original'),
                          title: movie.title,
                          width: 192,
                        ),
                        const SizedBox(width: 28),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              movie.title,
                              style: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                color: MobileTheme.textPrimary,
                                height: 1.08,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _buildMetaRow(movie, runtimeStr, center: false, isTablet: true),
                            if (movie.genres.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _buildGenres(movie.genres, wrap: true),
                            ],
                            if (movie.overview.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _buildSynopsis(movie.overview, isTablet: true),
                            ],
                            const SizedBox(height: 16),
                            _buildActionRow(isTablet: true),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  if (hasPoster)
                    Center(
                      child: _buildPosterImage(
                        movie.posterUrlSized('w342'),
                        fullUrl: movie.posterUrlSized('original'),
                        title: movie.title,
                        width: 144,
                      ),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    movie.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: MobileTheme.textPrimary,
                      height: 1.1,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildMetaRow(movie, runtimeStr, center: true, isTablet: false),
                  if (movie.genres.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildGenres(movie.genres, wrap: false),
                  ],
                  if (movie.overview.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildSynopsis(movie.overview, isTablet: false),
                  ],
                  const SizedBox(height: 14),
                  _buildActionRow(isTablet: false),
                ],
                if (!_isTv && (_details?.cast.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 24),
                  const Divider(height: 1, color: Colors.white12),
                  const SizedBox(height: 18),
                  CastCarousel(cast: _details!.cast),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPosterImage(
    String previewUrl, {
    required String fullUrl,
    required String title,
    required double width,
  }) {
    return GestureDetector(
      onTap: () => _showExpandedPoster(previewUrl, fullUrl, title),
      child: Container(
        width: width,
        height: width * 1.5,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: MobileTheme.borderStrong),
          boxShadow: const [
            BoxShadow(color: Colors.black87, blurRadius: 24, offset: Offset(0, 12)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.network(
          previewUrl,
          fit: BoxFit.cover,
          cacheWidth: 380,
          errorBuilder: (_, __, ___) => Container(color: MobileTheme.surfaceElevated),
        ),
      ),
    );
  }

  void _showExpandedPoster(String previewUrl, String fullUrl, String title) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close poster',
      barrierColor: Colors.black.withValues(alpha: 0.92),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogCtx, _, __) {
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(dialogCtx).pop(),
                  child: const SizedBox.expand(),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: AspectRatio(
                        aspectRatio: 2 / 3,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.network(
                              previewUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 380,
                              errorBuilder: (_, __, ___) => Container(color: MobileTheme.surfaceElevated),
                            ),
                            if (fullUrl.isNotEmpty && fullUrl != previewUrl)
                              Image.network(
                                fullUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: IconButton.filled(
                      tooltip: 'Close',
                      style: IconButton.styleFrom(
                        backgroundColor: MobileTheme.surface.withValues(alpha: 0.88),
                        foregroundColor: MobileTheme.textPrimary,
                      ),
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildMetaRow(MovieSummary movie, String runtimeStr, {required bool center, required bool isTablet}) {
    final fontSize = isTablet ? 14.0 : 12.0;
    final items = <Widget>[];

    if (movie.ratingScore > 0) {
      items.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 15, color: MobileTheme.accent),
          const SizedBox(width: 4),
          Text(
            movie.ratingScore.toStringAsFixed(1),
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.bold, color: MobileTheme.textPrimary),
          ),
          if (movie.voteCount > 0) ...[
            const SizedBox(width: 4),
            Text(
              '(${_formatVotes(movie.voteCount)} votes)',
              style: TextStyle(fontSize: fontSize - 1, color: MobileTheme.textSecondary),
            ),
          ],
        ],
      ));
    }

    if (movie.year.isNotEmpty) {
      items.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.calendar_today_rounded, size: 13, color: MobileTheme.textSecondary),
          const SizedBox(width: 4),
          Text(movie.year, style: TextStyle(fontSize: fontSize, color: MobileTheme.textBody)),
        ],
      ));
    }

    if (runtimeStr.isNotEmpty) {
      items.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.schedule_rounded, size: 14, color: MobileTheme.textSecondary),
          const SizedBox(width: 4),
          Text(runtimeStr, style: TextStyle(fontSize: fontSize, color: MobileTheme.textBody)),
        ],
      ));
    }

    if (movie.originalLanguage != null && movie.originalLanguage!.isNotEmpty) {
      items.add(Text(
        movie.originalLanguage!.toUpperCase(),
        style: TextStyle(fontSize: fontSize - 1, fontWeight: FontWeight.w600, color: MobileTheme.textSecondary),
      ));
    }

    if (_isTv && (_details?.status?.isNotEmpty == true || _details?.isOngoing == true)) {
      items.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: MobileTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: MobileTheme.borderStrong),
        ),
        child: Text(
          _details!.isOngoing ? 'Ongoing' : (_details!.status ?? ''),
          style: TextStyle(fontSize: fontSize - 1, fontWeight: FontWeight.w600, color: MobileTheme.textBody),
        ),
      ));
    }

    return Wrap(
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: items,
    );
  }

  Widget _buildGenres(List<Genre> genres, {required bool wrap}) {
    final chips = genres.map((g) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: MobileTheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: MobileTheme.borderSubtle),
        ),
        child: Text(
          g.name,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: MobileTheme.textBody),
        ),
      );
    }).toList();

    if (wrap) return Wrap(spacing: 8, runSpacing: 8, children: chips);

    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, idx) => chips[idx],
      ),
    );
  }

  Widget _buildSynopsis(String overview, {required bool isTablet}) {
    return GestureDetector(
      onTap: overview.length > 130 ? () => setState(() => _synopsisExpanded = !_synopsisExpanded) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            overview,
            maxLines: _synopsisExpanded ? null : 3,
            overflow: _synopsisExpanded ? null : TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isTablet ? 15 : 13,
              color: MobileTheme.textBody,
              height: 1.45,
            ),
          ),
          if (overview.length > 130)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _synopsisExpanded ? 'Show less' : 'Read more',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MobileTheme.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionRow({required bool isTablet}) {
    final activeTarget = _isTv ? _resolveActiveTvTarget() : null;
    final isPlayLocked = _isTv && ((_isFetchingDetails && _details == null) || _isLoadingSeason);
    final playLabel = isPlayLocked
        ? (_details == null ? 'Loading seasons...' : 'Loading episodes...')
        : _primaryPlayLabel();
    final playButton = SizedBox(
      height: 46,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: MobileTheme.accent,
          disabledBackgroundColor: MobileTheme.accent.withValues(alpha: 0.45),
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white70,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: isPlayLocked
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
              )
            : const Icon(Icons.play_arrow_rounded, size: 22),
        label: Text(
          playLabel,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
        ),
        onPressed: isPlayLocked
            ? null
            : () => _launchPlayback(
                  season: activeTarget?.season,
                  episode: activeTarget?.episode,
                ),
      ),
    );

    final watchlistButton = SizedBox(
      height: 46,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          backgroundColor: MobileTheme.surface.withValues(alpha: 0.9),
          foregroundColor: Colors.white,
          side: const BorderSide(color: MobileTheme.borderSubtle),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: Icon(
          _isWatchlisted ? Icons.check_rounded : Icons.add_rounded,
          size: 18,
          color: _isWatchlisted ? MobileTheme.accent : Colors.white,
        ),
        label: Text(
          _isWatchlisted ? 'In Watchlist' : 'Watchlist',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        onPressed: _toggleWatchlist,
      ),
    );

    final watchedButton = SizedBox(
      height: 46,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          backgroundColor: MobileTheme.surface.withValues(alpha: 0.9),
          foregroundColor: Colors.white,
          side: const BorderSide(color: MobileTheme.borderSubtle),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: Icon(
          Icons.check_circle_outline_rounded,
          size: 18,
          color: _isMarkedWatched ? MobileTheme.accent : MobileTheme.textSecondary,
        ),
        label: Text(
          _isMarkedWatched ? 'Watched' : 'Mark Watched',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        onPressed: _toggleMediaWatched,
      ),
    );

    if (isTablet) {
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          playButton,
          watchlistButton,
          watchedButton,
          if (_libraryItem != null && _libraryItem!.state != LibraryMediaState.none)
            _removeHistoryButton(),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        playButton,
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: watchlistButton),
            const SizedBox(width: 10),
            Expanded(child: watchedButton),
            if (_libraryItem != null && _libraryItem!.state != LibraryMediaState.none) ...[
              const SizedBox(width: 8),
              _removeHistoryButton(),
            ],
          ],
        ),
      ],
    );
  }

  String _formatPlaybackTime(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

  Widget _removeHistoryButton() {
    return SizedBox(
      height: 46,
      width: 46,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: MobileTheme.surface.withValues(alpha: 0.9),
          foregroundColor: MobileTheme.textSecondary,
          side: const BorderSide(color: MobileTheme.borderSubtle),
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: () async {
          await StorageService.instance.removeHistoryItem(_libraryItem!.mediaKey);
          await _loadLocalState();
        },
        child: const Tooltip(
          message: 'Remove from History',
          child: Icon(Icons.delete_outline_rounded, size: 19),
        ),
      ),
    );
  }

  Widget _buildEpisodesHeader(
    List<SeasonSummary> seasons,
    int currentSeasonIdx,
    bool allSeasonWatched,
    bool isTablet,
  ) {
    final released = _loadedSeason?.episodes.where((e) => !e.isUpcoming).toList() ?? const [];
    return Row(
      children: [
        const Text(
          'Episodes',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: MobileTheme.textPrimary),
        ),
        if (seasons.length == 1) ...[
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${seasons[0].name.isNotEmpty ? seasons[0].name : 'Season 1'} · ${seasons[0].episodeCount} eps',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MobileTheme.textSecondary),
            ),
          ),
        ] else
          const Spacer(),
        if (_loadedSeason != null && released.isNotEmpty)
          GestureDetector(
            onTap: () => _toggleSeasonWatched(allSeasonWatched),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: BoxDecoration(
                color: MobileTheme.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: MobileTheme.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: 15,
                    color: allSeasonWatched ? MobileTheme.accent : MobileTheme.textBody,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isTablet
                        ? (allSeasonWatched ? 'Unmark Season' : 'Mark Season Watched')
                        : (allSeasonWatched ? 'Unmark' : 'Mark Season'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MobileTheme.textBody),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSeasonSelectorBar(List<SeasonSummary> seasons, int currentSeasonIdx, bool isTablet) {
    final current = currentSeasonIdx >= 0 ? seasons[currentSeasonIdx] : null;
    final hasPrev = currentSeasonIdx > 0;
    final hasNext = currentSeasonIdx >= 0 && currentSeasonIdx < seasons.length - 1;

    return Row(
      children: [
        _navIconButton(
          Icons.chevron_left_rounded,
          enabled: hasPrev,
          onTap: () => _loadSeason(seasons[currentSeasonIdx - 1].seasonNumber),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: isTablet
              ? Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: MobileTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: MobileTheme.borderSubtle),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: seasons.any((s) => s.seasonNumber == _selectedSeasonNumber)
                          ? _selectedSeasonNumber
                          : seasons.first.seasonNumber,
                      isExpanded: true,
                      dropdownColor: MobileTheme.surfaceElevated,
                      style: const TextStyle(
                        fontFamily: MobileTheme.fontFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: MobileTheme.textPrimary,
                      ),
                      onChanged: (v) {
                        if (v != null) _loadSeason(v);
                      },
                      items: seasons
                          .map((s) => DropdownMenuItem(
                                value: s.seasonNumber,
                                child: Text(
                                  '${s.seasonNumber}. ${s.name.isNotEmpty ? s.name : 'Season ${s.seasonNumber}'} (${s.episodeCount} eps)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                )
              : GestureDetector(
                  onTap: () => _openSeasonPicker(seasons),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: MobileTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: MobileTheme.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            current?.name.isNotEmpty == true ? current!.name : 'Season $_selectedSeasonNumber',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: MobileTheme.textPrimary),
                          ),
                        ),
                        if (current != null && current.episodeCount > 0)
                          Text(
                            '${current.episodeCount} eps ',
                            style: const TextStyle(fontSize: 12, color: MobileTheme.textSecondary),
                          ),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: MobileTheme.textBody),
                      ],
                    ),
                  ),
                ),
        ),
        const SizedBox(width: 8),
        _navIconButton(
          Icons.chevron_right_rounded,
          enabled: hasNext,
          onTap: () => _loadSeason(seasons[currentSeasonIdx + 1].seasonNumber),
        ),
      ],
    );
  }

  Widget _navIconButton(IconData icon, {required bool enabled, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: 42,
        height: 44,
        decoration: BoxDecoration(
          color: MobileTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: MobileTheme.borderSubtle),
        ),
        child: Icon(
          icon,
          size: 20,
          color: enabled ? MobileTheme.textBody : MobileTheme.textMuted.withValues(alpha: 0.4),
        ),
      ),
    );
  }

  TvSeason? _chunksForSeason;
  List<List<TvEpisode>> _cachedChunks = const [];

  List<List<TvEpisode>> _episodeChunksFor(TvSeason? season, List<TvEpisode> allEps) {
    if (identical(_chunksForSeason, season)) return _cachedChunks;
    _chunksForSeason = season;
    final out = <List<TvEpisode>>[];
    for (int i = 0; i < allEps.length; i += _chunkSize) {
      final end = (i + _chunkSize < allEps.length) ? i + _chunkSize : allEps.length;
      out.add(allEps.sublist(i, end));
    }
    _cachedChunks = out;
    return out;
  }

  Widget _buildEpisodeCard(TvEpisode ep, {required bool isTablet}) {
    final prog = _episodeProgress['$_selectedSeasonNumber:${ep.episodeNumber}'];
    final watched = prog?.isCompleted == true;
    final ratio = (!watched && prog != null && prog.durationMs > 0)
        ? (prog.positionMs / prog.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final released = !ep.isUpcoming;
    final isHighlighted = widget.initialSeason != null &&
        _selectedSeasonNumber == widget.initialSeason &&
        widget.initialEpisode != null &&
        ep.episodeNumber == widget.initialEpisode;

    return Container(
      key: isHighlighted ? _highlightedEpisodeKey : null,
      padding: EdgeInsets.all(isTablet ? 12 : 10),
      decoration: BoxDecoration(
        color: MobileTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isHighlighted ? MobileTheme.accent : MobileTheme.borderSubtle,
          width: isHighlighted ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: released ? () => _launchPlayback(season: _selectedSeasonNumber, episode: ep.episodeNumber) : null,
                child: Opacity(
                  opacity: released ? 1.0 : 0.45,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: isTablet ? 140 : 112,
                      height: isTablet ? 78 : 64,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (ep.stillUrl.isNotEmpty)
                            Image.network(
                              ep.stillUrl,
                              fit: BoxFit.cover,
                              cacheWidth: ((isTablet ? 140 : 112) * MediaQuery.devicePixelRatioOf(context)).round().clamp(180, 480),
                              errorBuilder: (_, __, ___) => Container(
                                color: MobileTheme.rail,
                                child: Center(child: Text('E${ep.episodeNumber}', style: const TextStyle(color: MobileTheme.textMuted, fontSize: 12))),
                              ),
                            )
                          else
                            Container(
                              color: MobileTheme.rail,
                              child: Center(child: Text('E${ep.episodeNumber}', style: const TextStyle(color: MobileTheme.textMuted, fontSize: 12))),
                            ),
                          if (released)
                            Container(
                              color: Colors.black.withValues(alpha: 0.3),
                              child: const Center(
                                child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 24),
                              ),
                            ),
                          if (ratio > 0)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 3,
                                backgroundColor: MobileTheme.borderSubtle,
                                color: MobileTheme.accent,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: released ? () => _launchPlayback(season: _selectedSeasonNumber, episode: ep.episodeNumber) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RichText(
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        text: TextSpan(
                          style: const TextStyle(fontFamily: MobileTheme.fontFamily, height: 1.25),
                          children: [
                            TextSpan(
                              text: 'E${ep.episodeNumber} ',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: MobileTheme.textSecondary),
                            ),
                            TextSpan(
                              text: ep.name.isNotEmpty ? ep.name : 'Episode ${ep.episodeNumber}',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: MobileTheme.textPrimary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (ep.runtime != null && ep.runtime! > 0)
                            Text('${ep.runtime}m', style: const TextStyle(fontSize: 12, color: MobileTheme.textSecondary)),
                          if (!released)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: MobileTheme.surfaceElevated,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Unreleased ${ep.formattedAirDate}',
                                style: const TextStyle(fontSize: 11, color: Colors.amber),
                              ),
                            ),
                        ],
                      ),
                      if (isTablet && ep.overview.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          ep.overview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: MobileTheme.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (released) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => _toggleEpisodeWatched(ep),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: watched ? MobileTheme.accent.withValues(alpha: 0.16) : MobileTheme.surfaceElevated,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: watched ? MobileTheme.accent : MobileTheme.borderSubtle),
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: watched ? MobileTheme.accent : MobileTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!isTablet && ep.overview.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              ep.overview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: MobileTheme.textSecondary, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }
}
