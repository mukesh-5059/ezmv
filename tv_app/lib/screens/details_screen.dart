import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/cast_carousel.dart';
import '../widgets/resume_dialog.dart';
import '../widgets/stream_selector.dart';
import '../widgets/tv_focus_button.dart';
import 'player_screen.dart';
import 'series_episodes_screen.dart';

class DetailsScreen extends StatefulWidget {
  final String imdbId;
  final String mediaType;
  final int? tmdbId;
  final MovieSummary? initialMovie;

  DetailsScreen({
    super.key,
    String? imdbId,
    String? mediaType,
    int? tmdbId,
    MovieSummary? movie,
    MovieSummary? initialMovie,
  })  : imdbId = imdbId ?? movie?.imdbId ?? initialMovie?.imdbId ?? '',
        mediaType = mediaType ?? movie?.mediaType ?? initialMovie?.mediaType ?? 'movie',
        tmdbId = tmdbId ?? movie?.tmdbId ?? initialMovie?.tmdbId,
        initialMovie = initialMovie ?? movie;

  factory DetailsScreen.fromMovie(MovieSummary movie, {Key? key}) {
    return DetailsScreen(
      key: key,
      imdbId: movie.imdbId,
      mediaType: movie.mediaType,
      tmdbId: movie.tmdbId,
      initialMovie: movie,
    );
  }

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  MovieDetails? _details;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isInWatchlist = false;
  bool _isLaunchingPlayer = false;

  // Streams state
  List<StreamSource> _streams = [];

  // TV state
  int _selectedSeasonNumber = 1;
  TvSeason? _currentSeason;
  bool _isLoadingSeason = false;
  LibraryHistoryItem? _libraryItem;

  String get _effectiveImdbId =>
      (_details?.imdbId != null && _details!.imdbId.isNotEmpty)
          ? _details!.imdbId
          : widget.imdbId;

  int? get _effectiveTmdbId =>
      _details?.tmdbId ?? widget.tmdbId ?? widget.initialMovie?.tmdbId;

  final ScrollController _scrollController = ScrollController();
  final FocusNode _playButtonFocusNode = FocusNode();
  final FocusNode _episodesButtonFocusNode = FocusNode();
  final FocusNode _watchlistButtonFocusNode = FocusNode();
  final FocusNode _watchedButtonFocusNode = FocusNode();

  bool get _isTv => widget.mediaType == 'tv';

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _playButtonFocusNode.dispose();
    _episodesButtonFocusNode.dispose();
    _watchlistButtonFocusNode.dispose();
    _watchedButtonFocusNode.dispose();
    super.dispose();
  }

  Future<void> _refreshLocalState() async {
    final imdbId = _effectiveImdbId;
    final tmdbId = _effectiveTmdbId;
    final inWatchlist = await StorageService.instance.isWatchlisted(imdbId, tmdbId: tmdbId);
    final item = await StorageService.instance.getLibraryItem(
      imdbId,
      tmdbId: tmdbId,
      mediaType: widget.mediaType,
    );
    if (!mounted) return;
    setState(() {
      _isInWatchlist = inWatchlist;
      _libraryItem = item;
    });
  }

  Future<void> _loadInitialData() async {
    setState(() => _isLoading = true);

    await _refreshLocalState();

    try {
      final id = (widget.tmdbId != null && widget.tmdbId! > 0)
          ? widget.tmdbId
          : (widget.initialMovie?.tmdbId != null && widget.initialMovie!.tmdbId! > 0)
              ? widget.initialMovie!.tmdbId
              : widget.imdbId;
      final details = await ApiClient.instance.getMovieDetails(
        widget.mediaType,
        id,
        initialMovie: widget.initialMovie,
      );
      if (mounted) {
        setState(() {
          _details = details;
          _isLoading = false;
          if (_isTv && details.seasons.isNotEmpty) _isLoadingSeason = true;
        });

        if (_isTv) {
          await StorageService.instance.syncSeriesMetadata(details);
        }
        await _refreshLocalState();

        // If TV, load active/first season
        if (_isTv && details.seasons.isNotEmpty) {
          final preferredSeason = _libraryItem?.activeSeason ?? _libraryItem?.lastWatchedSeason;
          final hasPreferred = preferredSeason != null &&
              details.seasons.any((s) => s.seasonNumber == preferredSeason);
          final initialSeasonNum = hasPreferred
              ? preferredSeason
              : details.seasons.first.seasonNumber;
          final resolvedTmdbId = details.tmdbId ?? widget.tmdbId ?? widget.initialMovie?.tmdbId ?? 0;
          _loadSeason(initialSeasonNum, resolvedTmdbId);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load details: $e';
        });
      }
    }
  }

  Future<void> _loadSeason(int seasonNum, int tmdbId) async {
    if (tmdbId <= 0) {
      if (mounted && _isLoadingSeason) setState(() => _isLoadingSeason = false);
      return;
    }
    setState(() {
      _selectedSeasonNumber = seasonNum;
      _isLoadingSeason = true;
    });

    try {
      final season = await ApiClient.instance.getTvSeason(tmdbId, seasonNum);
      if (mounted) {
        setState(() {
          _currentSeason = season;
          _isLoadingSeason = false;
        });
        if (_details != null) {
          await StorageService.instance.syncSeriesMetadata(_details!, loadedSeason: season);
          await _refreshLocalState();
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingSeason = false);
    }
  }

  Future<void> _toggleWatchlist() async {
    final movie = _details ?? widget.initialMovie;
    if (movie == null) return;
    final inList = await StorageService.instance.toggleWatchlist(movie);
    if (mounted) {
      setState(() => _isInWatchlist = inList);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(inList ? 'Added to Watchlist' : 'Removed from Watchlist'),
          backgroundColor: inList ? Colors.green.shade800 : Colors.red.shade800,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  DateTime? _lastResumedFromPlayerAt;

  Future<void> _playTopStream() async {
    if (_isLaunchingPlayer) return;
    if (_streams.isNotEmpty) {
      _launchPlayer(_streams.first, _streams);
      return;
    }

    final effectiveImdbId = (_details?.imdbId != null && _details!.imdbId.isNotEmpty)
        ? _details!.imdbId
        : widget.imdbId;
    final genreList = (_details?.genres ?? widget.initialMovie?.genres ?? []).map((g) => g.name).toList();
    final releaseYear = int.tryParse((_details?.releaseDate ?? widget.initialMovie?.releaseDate ?? '').split('-').first);
    final selected = await StreamSelector.showModal(
      context: context,
      title: _details?.title ?? widget.initialMovie?.title ?? 'Playback',
      streams: _streams,
      imdbId: effectiveImdbId,
      mediaType: widget.mediaType,
      year: releaseYear,
      genres: genreList,
      originalLanguage: _details?.originalLanguage ?? widget.initialMovie?.originalLanguage,
      runtimeMinutes: _details?.runtime,
      autoPlay: true,
      onStreamsLoaded: (streams) {
        if (mounted) setState(() => _streams = streams);
      },
      onError: (err) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to fetch streams: $err'),
              backgroundColor: Colors.red.shade800,
            ),
          );
        }
      },
    );

    if (selected != null && mounted) {
      _launchPlayer(selected, _streams);
    }
  }

  ({int season, int episode}) _resolveActiveTvEpisode() {
    if (_libraryItem?.state == LibraryMediaState.watching &&
        _libraryItem?.activeSeason != null &&
        _libraryItem?.activeEpisode != null) {
      return (season: _libraryItem!.activeSeason!, episode: _libraryItem!.activeEpisode!);
    }
    final seasons = _details?.seasons ?? const <SeasonSummary>[];
    final firstRegular = seasons.where((s) => s.seasonNumber > 0).toList()
      ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    if (firstRegular.isNotEmpty) {
      return (season: firstRegular.first.seasonNumber, episode: 1);
    }
    if (seasons.isNotEmpty) {
      return (season: seasons.first.seasonNumber, episode: 1);
    }
    return (season: 1, episode: 1);
  }

  Future<void> _playActiveEpisode() async {
    if (_isLaunchingPlayer) return;
    final target = _resolveActiveTvEpisode();
    final showTitle = _details?.title ?? widget.initialMovie?.title ?? 'TV Show';
    TvEpisode? matchedEp;
    if (_currentSeason?.seasonNumber == target.season) {
      for (final ep in _currentSeason!.episodes) {
        if (ep.episodeNumber == target.episode) {
          matchedEp = ep;
          break;
        }
      }
    }
    final epTitle = matchedEp != null && matchedEp.name.isNotEmpty
        ? '$showTitle S${target.season}E${target.episode}: ${matchedEp.name}'
        : '$showTitle S${target.season}E${target.episode}';
    final effectiveImdbId = _effectiveImdbId;
    List<StreamSource> loadedStreams = [];
    final genreList = (_details?.genres ?? widget.initialMovie?.genres ?? []).map((g) => g.name).toList();

    final selected = await StreamSelector.showModal(
      context: context,
      title: epTitle,
      imdbId: effectiveImdbId,
      tmdbId: _details?.tmdbId ?? widget.tmdbId ?? widget.initialMovie?.tmdbId,
      mediaType: 'tv',
      season: target.season,
      episode: target.episode,
      seasonData: _currentSeason,
      episodeData: matchedEp,
      year: int.tryParse((_details?.releaseDate ?? widget.initialMovie?.releaseDate ?? '').split('-').first),
      genres: genreList,
      originalLanguage: _details?.originalLanguage ?? widget.initialMovie?.originalLanguage,
      runtimeMinutes: matchedEp?.runtime,
      autoPlay: true,
      onStreamsLoaded: (streams) => loadedStreams = streams,
      onError: (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to fetch streams: $err'),
            backgroundColor: Colors.red.shade800,
          ),
        );
      },
    );

    if (selected != null && mounted) {
      _launchPlayer(
        selected,
        loadedStreams.isNotEmpty ? loadedStreams : [selected],
        season: target.season,
        episode: target.episode,
      );
    }
  }

  Future<void> _openEpisodesScreen() async {
    final details = _details;
    if (details == null || details.seasons.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SeriesEpisodesScreen(
          details: details,
          initialSeasonNumber: _selectedSeasonNumber,
          initialSeason: _currentSeason,
        ),
      ),
    );
    if (mounted) {
      await _refreshLocalState();
    }
  }

  Future<void> _toggleMediaWatched() async {
    final media = _details ?? widget.initialMovie;
    if (media == null) return;
    final currentlyWatched = _isMediaMarkedWatched();
    await StorageService.instance.setMediaWatched(
      media,
      watched: !currentlyWatched,
      seasons: _details?.seasons,
      seriesStatus: _details?.status,
      isOngoing: _details?.isOngoing,
    );
    await _refreshLocalState();
  }

  bool _isMediaMarkedWatched() {
    if (!_isTv) {
      return StorageService.instance.isCompletedSync(_effectiveImdbId) ||
          _libraryItem?.state == LibraryMediaState.completed;
    }
    return _libraryItem?.state == LibraryMediaState.completed ||
        _libraryItem?.state == LibraryMediaState.caughtUp;
  }

  String _primaryPlayLabel() {
    if (!_isTv) {
      if (_libraryItem?.state == LibraryMediaState.watching &&
          (_libraryItem?.activePositionMs ?? 0) >= 10000) {
        return 'Resume';
      }
      return 'Play Now';
    }
    final target = _resolveActiveTvEpisode();
    if (_libraryItem?.state == LibraryMediaState.watching && _libraryItem?.activeSeason != null) {
      return (_libraryItem?.activePositionMs ?? 0) >= 10000
          ? 'Resume S${target.season} E${target.episode}'
          : 'Up Next S${target.season} E${target.episode}';
    }
    return 'Play S${target.season} E${target.episode}';
  }

  Future<void> _launchPlayer(StreamSource stream, List<StreamSource> allStreams, {int? season, int? episode}) async {
    if (_isLaunchingPlayer) {
      debugPrint('[DETAILS_DEBUG] _launchPlayer blocked: already launching player');
      return;
    }
    _isLaunchingPlayer = true;
    final title = _details?.title ?? widget.initialMovie?.title ?? 'Playback';
    final poster = _details?.posterPath ?? widget.initialMovie?.posterPath;
    final backdrop = _details?.backdropPath ?? widget.initialMovie?.backdropPath;
    final effectiveImdbId = (_details?.imdbId != null && _details!.imdbId.isNotEmpty)
        ? _details!.imdbId
        : widget.imdbId;
    final effectiveTmdbId = _details?.tmdbId ?? widget.tmdbId ?? widget.initialMovie?.tmdbId;

    int initialPosSec = 0;
    int? targetSeason = season;
    int? targetEpisode = episode;
    try {
      if (_isTv && targetSeason != null && targetEpisode != null) {
        final epProg = await StorageService.instance.getEpisodeProgress(
          effectiveImdbId,
          tmdbId: effectiveTmdbId,
          season: targetSeason,
          episode: targetEpisode,
        );
        if (epProg != null && !epProg.isCompleted && epProg.progress < 0.92 && epProg.positionMs >= 10000) {
          initialPosSec = epProg.positionMs ~/ 1000;
        }
      } else {
        final savedEntry = await StorageService.instance.getContinueWatchingEntry(
          effectiveImdbId,
          tmdbId: effectiveTmdbId,
        );
        if (savedEntry != null && savedEntry.progress < 0.92) {
          if (_isTv && targetSeason == null && savedEntry.season != null && savedEntry.episode != null) {
            targetSeason = savedEntry.season;
            targetEpisode = savedEntry.episode;
          }
          if (!_isTv || (savedEntry.season == targetSeason && savedEntry.episode == targetEpisode)) {
            initialPosSec = savedEntry.positionMs ~/ 1000;
          }
        }
        debugPrint('[DETAILS_DEBUG] _launchPlayer: title=$title, effectiveImdbId=$effectiveImdbId, effectiveTmdbId=$effectiveTmdbId, savedEntryPos=${savedEntry?.positionMs}ms, computedInitialPosSec=$initialPosSec');
      }
    } catch (e) {
      debugPrint('[DETAILS_DEBUG] _launchPlayer error reading continue watching: $e');
    }

    if (initialPosSec >= 15 && mounted) {
      final resumeChoice = await ResumeDialog.show(
        context: context,
        savedSeconds: initialPosSec,
        formatDuration: _formatDuration,
      );
      if (resumeChoice == null) return;
      if (resumeChoice == false) initialPosSec = 0;
    }

    if (!mounted) {
      _isLaunchingPlayer = false;
      return;
    }

    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            streamUrl: stream.url,
            headers: stream.headers,
            movieTitle: title,
            imdbId: effectiveImdbId,
            tmdbId: effectiveTmdbId,
            mediaType: widget.mediaType,
            season: targetSeason,
            episode: targetEpisode,
            initialPositionSeconds: initialPosSec,
            posterPath: poster,
            backdropPath: backdrop,
            availableStreams: allStreams,
            initialSubtitles: stream.subtitles,
            provider: stream.provider,
            quality: stream.quality,
            seasons: _details?.seasons,
            overview: _details?.overview ?? widget.initialMovie?.overview,
            releaseDate: _details?.releaseDate ?? widget.initialMovie?.releaseDate,
            ratingScore: _details?.voteAverage ?? widget.initialMovie?.ratingScore,
            voteCount: _details?.voteCount ?? widget.initialMovie?.voteCount,
            genres: _details?.genres.map((g) => g.name).toList() ?? widget.initialMovie?.genres.map((g) => g.name).toList(),
            originalLanguage: _details?.originalLanguage ?? widget.initialMovie?.originalLanguage,
            seriesStatus: _details?.status,
            isOngoing: _details?.isOngoing ?? false,
          ),
        ),
      );
      _lastResumedFromPlayerAt = DateTime.now();
      if (mounted) {
        await _refreshLocalState();
      }
    } finally {
      _isLaunchingPlayer = false;
    }
  }

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final title = _details?.title ?? widget.initialMovie?.title ?? '';
    final backdropUrl = _details?.backdropUrl.isNotEmpty == true
        ? _details!.backdropUrl
        : (widget.initialMovie?.backdropUrl ?? '');
    final posterUrl = _details?.posterUrl.isNotEmpty == true
        ? _details!.posterUrl
        : (widget.initialMovie?.posterUrl ?? '');
    final rating = _details?.ratingScore ?? widget.initialMovie?.ratingScore ?? 0.0;
    final voteCount = _details?.voteCount ?? widget.initialMovie?.voteCount ?? 0;
    final year = _details?.year.isNotEmpty == true
        ? _details!.year
        : (widget.initialMovie?.year ?? '');
    final runtime = _details?.formattedRuntime ?? '';
    final overview = _details?.overview.isNotEmpty == true
        ? _details!.overview
        : (widget.initialMovie?.overview ?? '');
    final genres = _details?.genreNamesString ??
        widget.initialMovie?.genres.map((g) => g.name).join(', ') ?? '';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastResumedFromPlayerAt != null &&
            now.difference(_lastResumedFromPlayerAt!).inMilliseconds < 500) {
          return;
        }
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
      backgroundColor: TVTheme.background,
      body: _isLoading && _details == null && widget.initialMovie == null
          ? const Center(
              child: CircularProgressIndicator(color: TVTheme.primary),
            )
          : _errorMessage != null && _details == null && widget.initialMovie == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: TVTheme.primary),
                      const SizedBox(height: 16),
                      Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.white, fontSize: 16),
                      ),
                      const SizedBox(height: 16),
                      TvFocusButton(
                        label: 'Retry',
                        onPressed: _loadInitialData,
                      ),
                    ],
                  ),
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
          // Background Backdrop Layer
          if (backdropUrl.isNotEmpty)
            Positioned.fill(
              child: CachedNetworkImage(
                imageUrl: backdropUrl,
                fit: BoxFit.cover,
                memCacheWidth: 1280,
                memCacheHeight: 720,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                errorWidget: (context, url, error) => const SizedBox.shrink(),
              ),
            ),

          // Dark Gradient Scrim Layer
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.45),
                    Colors.black.withValues(alpha: 0.82),
                    TVTheme.background,
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),

          // Main Scrollable Content
          SafeArea(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(
                horizontal: TVTheme.overscanMargin,
                vertical: 32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Row: Poster & Metadata
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Poster
                      if (posterUrl.isNotEmpty)
                        ClipRRect(
                          borderRadius: TVTheme.borderRadiusMd,
                          child: Container(
                            width: 200,
                            height: 300,
                            color: TVTheme.surface,
                            child: CachedNetworkImage(
                              imageUrl: posterUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: 200,
                              memCacheHeight: 300,
                              fadeInDuration: Duration.zero,
                              fadeOutDuration: Duration.zero,
                              errorWidget: (context, url, error) => const Center(
                                child: Icon(Icons.movie, size: 54, color: Colors.white38),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 36),

                      // Metadata column
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Title
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: -0.6,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Badges Row
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                if (rating > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF5C518),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.star, size: 14, color: Colors.black),
                                        const SizedBox(width: 4),
                                        Text(
                                          rating.toStringAsFixed(1),
                                          style: const TextStyle(
                                            color: Colors.black,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (voteCount > 0)
                                  Text(
                                    '($voteCount votes)',
                                    style: const TextStyle(color: TVTheme.textSecondary, fontSize: 13),
                                  ),
                                if (year.isNotEmpty)
                                  Text(
                                    year,
                                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                                  ),
                                if (runtime.isNotEmpty)
                                  Text(
                                    runtime,
                                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                                  ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white38),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    widget.mediaType.toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (_isTv && (_details?.status?.isNotEmpty ?? false)) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: (_details?.isOngoing ?? false) ? Colors.greenAccent : Colors.white38,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      (_details?.isOngoing ?? false) ? 'ONGOING' : 'ENDED',
                                      style: TextStyle(
                                        color: (_details?.isOngoing ?? false) ? Colors.greenAccent : Colors.white70,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                                if ((!_isTv && StorageService.instance.isCompletedSync(_effectiveImdbId)) ||
                                    _libraryItem?.state == LibraryMediaState.completed)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: TVTheme.primary,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.check_rounded, size: 14, color: Colors.white),
                                        SizedBox(width: 4),
                                        Text(
                                          'WATCHED',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else if (_isTv && _libraryItem?.state == LibraryMediaState.caughtUp)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.teal.shade700,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.done_all_rounded, size: 14, color: Colors.white),
                                        SizedBox(width: 4),
                                        Text(
                                          'CAUGHT UP',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            // Genres
                            if (genres.isNotEmpty)
                              Text(
                                genres,
                                style: const TextStyle(
                                  color: TVTheme.textSecondary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            const SizedBox(height: 14),

                            // Overview
                            if (overview.isNotEmpty)
                              Text(
                                overview,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  height: 1.45,
                                ),
                              ),
                            const SizedBox(height: 24),

                            // Action Buttons Row
                            Wrap(
                              spacing: 14,
                              runSpacing: 12,
                              children: [
                                (() {
                                  final isPlayLocked = _isTv && ((_isLoading && _details == null) || _isLoadingSeason);
                                  final playLabel = isPlayLocked
                                      ? (_details == null ? 'Loading seasons...' : 'Loading episodes...')
                                      : _primaryPlayLabel();
                                  return TvFocusButton(
                                    focusNode: _playButtonFocusNode,
                                    autofocus: true,
                                    label: playLabel,
                                    isPrimary: !isPlayLocked,
                                    color: isPlayLocked ? TVTheme.surfaceElevated : null,
                                    icon: isPlayLocked ? Icons.hourglass_top_rounded : Icons.play_arrow,
                                    onPressed: isPlayLocked
                                        ? () {}
                                        : () {
                                            if (_isTv) {
                                              _playActiveEpisode();
                                            } else {
                                              _playTopStream();
                                            }
                                          },
                                  );
                                })(),
                                if (_isTv && _isLoading && _details == null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: TVTheme.surface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: TVTheme.surfaceElevated),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: TVTheme.accent),
                                        ),
                                        SizedBox(width: 8),
                                        Text('Loading seasons...', style: TextStyle(color: Colors.white70, fontSize: 13)),
                                      ],
                                    ),
                                  ),
                                if (_isTv && _details?.seasons.isNotEmpty == true)
                                  TvFocusButton(
                                    focusNode: _episodesButtonFocusNode,
                                    label: 'Episodes & Seasons',
                                    isPrimary: false,
                                    icon: Icons.video_library_rounded,
                                    onPressed: _openEpisodesScreen,
                                  ),
                                TvFocusButton(
                                  focusNode: _watchlistButtonFocusNode,
                                  label: _isInWatchlist ? 'In Watchlist' : 'Watchlist',
                                  isPrimary: false,
                                  icon: _isInWatchlist ? Icons.check : Icons.bookmark_add_outlined,
                                  onPressed: _toggleWatchlist,
                                ),
                                TvFocusButton(
                                  focusNode: _watchedButtonFocusNode,
                                  label: _isMediaMarkedWatched() ? 'Watched' : 'Mark Watched',
                                  isPrimary: false,
                                  icon: _isMediaMarkedWatched()
                                      ? Icons.check_circle_rounded
                                      : Icons.check_circle_outline,
                                  onPressed: _toggleMediaWatched,
                                ),
                                if (_libraryItem != null && _libraryItem!.state != LibraryMediaState.none)
                                  TvFocusButton(
                                    label: 'Remove from History',
                                    isPrimary: false,
                                    icon: Icons.delete_outline_rounded,
                                    onPressed: () async {
                                      await StorageService.instance.removeHistoryItem(_libraryItem!.mediaKey);
                                      await _refreshLocalState();
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 36),

                  // Cast Carousel Row
                  if (_details?.cast.isNotEmpty == true) ...[
                    CastCarousel(cast: _details!.cast),
                    const SizedBox(height: 32),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  }
}
