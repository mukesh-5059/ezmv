import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/resume_dialog.dart';
import '../widgets/stream_selector.dart';
import '../widgets/tv_focus_button.dart';
import '../widgets/tv_shortcuts.dart';
import 'player_screen.dart';

class SeriesEpisodesScreen extends StatefulWidget {
  final MovieDetails details;
  final int initialSeasonNumber;
  final TvSeason? initialSeason;

  const SeriesEpisodesScreen({
    super.key,
    required this.details,
    this.initialSeasonNumber = 1,
    this.initialSeason,
  });

  @override
  State<SeriesEpisodesScreen> createState() => _SeriesEpisodesScreenState();
}

class _SeriesEpisodesScreenState extends State<SeriesEpisodesScreen> {
  late final List<SeasonSummary> _orderedSeasons;
  final Map<int, TvSeason> _seasonCache = {};
  final Map<int, FocusNode> _seasonFocusNodes = {};
  final Map<int, FocusNode> _episodeFocusNodes = {};
  final Map<int, FocusNode> _episodeToggleFocusNodes = {};
  final FocusNode _seasonToggleFocusNode = FocusNode(debugLabel: 'season_toggle_watched');

  int _selectedSeasonNumber = 1;
  bool _isLoadingSeason = false;
  bool _isLaunchingPlayer = false;
  Map<String, EpisodeProgressRecord> _episodeProgress = {};
  LibraryHistoryItem? _libraryItem;

  @override
  void initState() {
    super.initState();
    final regular = widget.details.seasons.where((s) => s.seasonNumber > 0).toList()
      ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    final specials = widget.details.seasons.where((s) => s.seasonNumber == 0).toList();
    _orderedSeasons = [...regular, ...specials];

    if (widget.initialSeason != null) {
      _seasonCache[widget.initialSeason!.seasonNumber] = widget.initialSeason!;
    }
    _selectedSeasonNumber = _orderedSeasons.any((s) => s.seasonNumber == widget.initialSeasonNumber)
        ? widget.initialSeasonNumber
        : (_orderedSeasons.isNotEmpty ? _orderedSeasons.first.seasonNumber : 1);

    _refreshProgress();
    if (!_seasonCache.containsKey(_selectedSeasonNumber)) {
      _loadSeason(_selectedSeasonNumber);
    }
  }

  @override
  void dispose() {
    for (final n in _seasonFocusNodes.values) {
      n.dispose();
    }
    for (final n in _episodeFocusNodes.values) {
      n.dispose();
    }
    for (final n in _episodeToggleFocusNodes.values) {
      n.dispose();
    }
    _seasonToggleFocusNode.dispose();
    super.dispose();
  }

  FocusNode _getSeasonFocusNode(int seasonNum) =>
      _seasonFocusNodes.putIfAbsent(seasonNum, () => FocusNode(debugLabel: 'season_$seasonNum'));

  FocusNode _getEpisodeFocusNode(int epNum) =>
      _episodeFocusNodes.putIfAbsent(epNum, () => FocusNode(debugLabel: 'ep_$epNum'));

  FocusNode _getEpisodeToggleFocusNode(int epNum) =>
      _episodeToggleFocusNodes.putIfAbsent(epNum, () => FocusNode(debugLabel: 'ep_toggle_$epNum'));

  Future<void> _refreshProgress() async {
    final epMap = await StorageService.instance.getShowEpisodeProgressMap(
      widget.details.imdbId,
      tmdbId: widget.details.tmdbId,
    );
    final item = await StorageService.instance.getLibraryItem(
      widget.details.imdbId,
      tmdbId: widget.details.tmdbId,
      mediaType: 'tv',
    );
    if (!mounted) return;
    setState(() {
      _episodeProgress = epMap;
      _libraryItem = item;
    });
  }

  Future<void> _loadSeason(int seasonNum) async {
    setState(() {
      _selectedSeasonNumber = seasonNum;
      _isLoadingSeason = !_seasonCache.containsKey(seasonNum);
    });
    if (_seasonCache.containsKey(seasonNum)) return;

    final tmdbId = widget.details.tmdbId ?? 0;
    if (tmdbId <= 0) {
      if (mounted) setState(() => _isLoadingSeason = false);
      return;
    }

    try {
      final season = await ApiClient.instance.getTvSeason(tmdbId, seasonNum);
      if (!mounted) return;
      _seasonCache[seasonNum] = season;
      setState(() => _isLoadingSeason = false);
      await StorageService.instance.syncSeriesMetadata(widget.details, loadedSeason: season);
      await _refreshProgress();
    } catch (_) {
      if (mounted) setState(() => _isLoadingSeason = false);
    }
  }

  bool _isEpisodeCompleted(int seasonNum, int epNum) {
    final rec = _episodeProgress['$seasonNum:$epNum'];
    if (rec?.isCompleted == true) return true;
    return StorageService.instance.isEpisodeCompletedSync(
      widget.details.imdbId,
      seasonNum,
      epNum,
    );
  }

  Future<void> _toggleEpisodeWatched(TvEpisode ep) async {
    final currentlyWatched = _isEpisodeCompleted(_selectedSeasonNumber, ep.episodeNumber);
    await StorageService.instance.setEpisodeWatched(
      widget.details,
      season: _selectedSeasonNumber,
      episode: ep.episodeNumber,
      watched: !currentlyWatched,
      seasons: widget.details.seasons,
      seriesStatus: widget.details.status,
      isOngoing: widget.details.isOngoing,
      durationMs: ep.runtime != null && ep.runtime! > 0 ? ep.runtime! * 60000 : null,
    );
    await _refreshProgress();
  }

  Future<void> _toggleSeasonWatched(TvSeason season) async {
    final released = season.episodes.where((e) => !e.isUpcoming).toList();
    if (released.isEmpty) return;
    final allWatched = released.every((e) => _isEpisodeCompleted(season.seasonNumber, e.episodeNumber));
    await StorageService.instance.setSeasonWatched(
      widget.details,
      season: season,
      watched: !allWatched,
      seasons: widget.details.seasons,
      seriesStatus: widget.details.status,
      isOngoing: widget.details.isOngoing,
    );
    await _refreshProgress();
  }

  Future<void> _playEpisode(TvEpisode episode) async {
    if (_isLaunchingPlayer) return;
    final epTitle = '${widget.details.title} S${_selectedSeasonNumber}E${episode.episodeNumber}: ${episode.name}';
    List<StreamSource> loadedStreams = [];
    final genreList = widget.details.genres.map((g) => g.name).toList();

    final selected = await StreamSelector.showModal(
      context: context,
      title: epTitle,
      imdbId: widget.details.imdbId,
      tmdbId: widget.details.tmdbId,
      mediaType: 'tv',
      season: _selectedSeasonNumber,
      episode: episode.episodeNumber,
      seasonData: _seasonCache[_selectedSeasonNumber],
      episodeData: episode,
      year: int.tryParse(widget.details.releaseDate.split('-').first),
      genres: genreList,
      originalLanguage: widget.details.originalLanguage,
      runtimeMinutes: episode.runtime,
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

    if (selected == null || !mounted) return;
    _isLaunchingPlayer = true;

    try {
      int initialPosSec = 0;
      final epProg = await StorageService.instance.getEpisodeProgress(
        widget.details.imdbId,
        tmdbId: widget.details.tmdbId,
        season: _selectedSeasonNumber,
        episode: episode.episodeNumber,
      );
      if (epProg != null && !epProg.isCompleted && epProg.progress < 0.92 && epProg.positionMs >= 10000) {
        initialPosSec = epProg.positionMs ~/ 1000;
      }
      if (initialPosSec >= 15 && mounted) {
        final resumeChoice = await ResumeDialog.show(
          context: context,
          savedSeconds: initialPosSec,
          formatDuration: (secs) {
            final h = secs ~/ 3600;
            final m = (secs % 3600) ~/ 60;
            final s = secs % 60;
            String two(int n) => n.toString().padLeft(2, '0');
            return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
          },
        );
        if (resumeChoice == null) return;
        if (resumeChoice == false) initialPosSec = 0;
      }
      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            streamUrl: selected.url,
            headers: selected.headers,
            movieTitle: widget.details.title,
            imdbId: widget.details.imdbId,
            tmdbId: widget.details.tmdbId,
            mediaType: 'tv',
            season: _selectedSeasonNumber,
            episode: episode.episodeNumber,
            initialPositionSeconds: initialPosSec,
            posterPath: widget.details.posterPath,
            backdropPath: widget.details.backdropPath,
            availableStreams: loadedStreams.isNotEmpty ? loadedStreams : [selected],
            initialSubtitles: selected.subtitles,
            provider: selected.provider,
            quality: selected.quality,
            seasons: widget.details.seasons,
            overview: widget.details.overview,
            releaseDate: widget.details.releaseDate,
            ratingScore: widget.details.voteAverage,
            voteCount: widget.details.voteCount,
            genres: genreList,
            originalLanguage: widget.details.originalLanguage,
            seriesStatus: widget.details.status,
            isOngoing: widget.details.isOngoing,
          ),
        ),
      );
      if (mounted) {
        await _refreshProgress();
      }
    } finally {
      _isLaunchingPlayer = false;
    }
  }

  int _watchedCountForSeason(int seasonNum, TvSeason? loaded) {
    if (loaded != null) {
      return loaded.episodes
          .where((e) => _isEpisodeCompleted(seasonNum, e.episodeNumber))
          .length;
    }
    return _episodeProgress.values
        .where((r) => r.season == seasonNum && r.isCompleted)
        .length;
  }

  void _focusRightPane(TvSeason? season) {
    final firstEp = season?.episodes.firstOrNull;
    if (firstEp != null) {
      _getEpisodeFocusNode(firstEp.episodeNumber).requestFocus();
    } else {
      _seasonToggleFocusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentSeason = _seasonCache[_selectedSeasonNumber];
    final episodes = currentSeason?.episodes ?? const <TvEpisode>[];
    final releasedCount = episodes.where((e) => !e.isUpcoming).length;
    final watchedInSeason = _watchedCountForSeason(_selectedSeasonNumber, currentSeason);
    final allSeasonWatched = releasedCount > 0 &&
        episodes
            .where((e) => !e.isUpcoming)
            .every((e) => _isEpisodeCompleted(_selectedSeasonNumber, e.episodeNumber));

    return Scaffold(
      backgroundColor: TVTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TVTheme.overscanMargin,
            vertical: 22,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TvFocusButton(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    isPrimary: false,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.details.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.details.isOngoing ? "Ongoing Series" : "Ended Series"}'
                          '${_libraryItem != null && _libraryItem!.completedEpisodesCount > 0 ? " • ${_libraryItem!.completedEpisodesCount} episodes watched" : ""}',
                          style: const TextStyle(color: TVTheme.textSecondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Pane: Seasons
                    SizedBox(
                      width: 250,
                      child: ListView.separated(
                        itemCount: _orderedSeasons.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          final s = _orderedSeasons[idx];
                          final isSelected = s.seasonNumber == _selectedSeasonNumber;
                          final cached = _seasonCache[s.seasonNumber];
                          final total = cached?.episodes.length ?? s.episodeCount;
                          final watched = _watchedCountForSeason(s.seasonNumber, cached);
                          final allDone = total > 0 && watched >= total;

                          return _SeasonTile(
                            focusNode: _getSeasonFocusNode(s.seasonNumber),
                            autofocus: isSelected,
                            label: s.name.isNotEmpty
                                ? s.name
                                : (s.seasonNumber == 0 ? 'Specials' : 'Season ${s.seasonNumber}'),
                            subtitle: total > 0 ? '$watched / $total watched' : '$watched watched',
                            isSelected: isSelected,
                            isAllWatched: allDone,
                            onRight: () {
                              if (isSelected) {
                                _focusRightPane(currentSeason);
                              } else {
                                _loadSeason(s.seasonNumber);
                              }
                            },
                            onPressed: () => _loadSeason(s.seasonNumber),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 24),
                    // Right Pane: Season Action Bar + Vertical Episodes
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                currentSeason?.name.isNotEmpty == true
                                    ? currentSeason!.name
                                    : (_selectedSeasonNumber == 0
                                        ? 'Specials'
                                        : 'Season $_selectedSeasonNumber'),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                '$watchedInSeason / ${episodes.length} watched',
                                style: const TextStyle(color: TVTheme.textSecondary, fontSize: 14),
                              ),
                              const Spacer(),
                              if (currentSeason != null && releasedCount > 0)
                                Focus(
                                  onKeyEvent: (node, event) {
                                    if (event is KeyDownEvent &&
                                        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                                      _getSeasonFocusNode(_selectedSeasonNumber).requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: TvFocusButton(
                                    focusNode: _seasonToggleFocusNode,
                                    icon: allSeasonWatched
                                        ? Icons.remove_done_rounded
                                        : Icons.done_all_rounded,
                                    label: allSeasonWatched
                                        ? 'Mark Season Unwatched'
                                        : 'Mark Season Watched',
                                    isPrimary: false,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 9,
                                    ),
                                    fontSize: 13,
                                    onPressed: () => _toggleSeasonWatched(currentSeason),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Expanded(
                            child: _isLoadingSeason
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      color: TVTheme.primary,
                                      strokeWidth: 3,
                                    ),
                                  )
                                : episodes.isEmpty
                                    ? const Center(
                                        child: Text(
                                          'No episodes available for this season.',
                                          style: TextStyle(color: TVTheme.textSecondary),
                                        ),
                                      )
                                    : ListView.separated(
                                        itemCount: episodes.length,
                                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                                        itemBuilder: (ctx, idx) {
                                          final ep = episodes[idx];
                                          final epProg = _episodeProgress[
                                              '$_selectedSeasonNumber:${ep.episodeNumber}'];
                                          final isCompleted = _isEpisodeCompleted(
                                            _selectedSeasonNumber,
                                            ep.episodeNumber,
                                          );
                                          return _EpisodeListRow(
                                            episode: ep,
                                            isCompleted: isCompleted,
                                            progress: isCompleted ? 0.0 : (epProg?.progress ?? 0.0),
                                            cardFocusNode: _getEpisodeFocusNode(ep.episodeNumber),
                                            toggleFocusNode:
                                                _getEpisodeToggleFocusNode(ep.episodeNumber),
                                            onLeftFromCard: () =>
                                                _getSeasonFocusNode(_selectedSeasonNumber)
                                                    .requestFocus(),
                                            onPlay: () => _playEpisode(ep),
                                            onToggleWatched: () => _toggleEpisodeWatched(ep),
                                          );
                                        },
                                      ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeasonTile extends StatefulWidget {
  final FocusNode focusNode;
  final bool autofocus;
  final String label;
  final String subtitle;
  final bool isSelected;
  final bool isAllWatched;
  final VoidCallback onRight;
  final VoidCallback onPressed;

  const _SeasonTile({
    required this.focusNode,
    this.autofocus = false,
    required this.label,
    required this.subtitle,
    required this.isSelected,
    required this.isAllWatched,
    required this.onRight,
    required this.onPressed,
  });

  @override
  State<_SeasonTile> createState() => _SeasonTileState();
}

class _SeasonTileState extends State<_SeasonTile> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.4,
            duration: const Duration(milliseconds: 160),
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight();
          return KeyEventResult.handled;
        }
        return TvShortcuts.handleKeyEvent(event, onActivate: widget.onPressed);
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? TVTheme.primary.withValues(alpha: 0.22)
                : (_isFocused ? TVTheme.surfaceElevated : TVTheme.surface),
            borderRadius: TVTheme.borderRadiusMd,
            border: Border.all(
              color: _isFocused
                  ? Colors.white
                  : (widget.isSelected ? TVTheme.primary : Colors.white12),
              width: _isFocused ? 2.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: widget.isSelected ? FontWeight.bold : FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: const TextStyle(color: TVTheme.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (widget.isAllWatched)
                const Icon(Icons.check_circle_rounded, color: TVTheme.primary, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeListRow extends StatefulWidget {
  final TvEpisode episode;
  final bool isCompleted;
  final double progress;
  final FocusNode cardFocusNode;
  final FocusNode toggleFocusNode;
  final VoidCallback onLeftFromCard;
  final VoidCallback onPlay;
  final VoidCallback onToggleWatched;

  const _EpisodeListRow({
    required this.episode,
    required this.isCompleted,
    required this.progress,
    required this.cardFocusNode,
    required this.toggleFocusNode,
    required this.onLeftFromCard,
    required this.onPlay,
    required this.onToggleWatched,
  });

  @override
  State<_EpisodeListRow> createState() => _EpisodeListRowState();
}

class _EpisodeListRowState extends State<_EpisodeListRow> {
  bool _isCardFocused = false;
  bool _isToggleFocused = false;

  @override
  Widget build(BuildContext context) {
    final ep = widget.episode;
    final stillUrl = ep.stillUrl;
    final metaParts = <String>[
      if (ep.formattedRuntime.isNotEmpty) ep.formattedRuntime,
      if (ep.formattedAirDate.isNotEmpty)
        ep.isUpcoming ? 'Airs ${ep.formattedAirDate}' : ep.formattedAirDate,
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Focus(
            focusNode: widget.cardFocusNode,
            onFocusChange: (f) {
              setState(() => _isCardFocused = f);
              if (f) {
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.4,
                  duration: const Duration(milliseconds: 160),
                );
              }
            },
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  widget.onLeftFromCard();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  widget.toggleFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
              }
              return TvShortcuts.handleKeyEvent(event, onActivate: widget.onPlay);
            },
            child: GestureDetector(
              onTap: widget.onPlay,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _isCardFocused ? TVTheme.surfaceElevated : TVTheme.surface,
                  borderRadius: TVTheme.borderRadiusMd,
                  border: Border.all(
                    color: _isCardFocused ? Colors.white : Colors.white12,
                    width: _isCardFocused ? 2.5 : 1.0,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 192,
                        height: 108,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(color: TVTheme.background),
                            if (stillUrl.isNotEmpty)
                              CachedNetworkImage(
                                imageUrl: stillUrl,
                                fit: BoxFit.cover,
                                memCacheWidth: 320,
                                memCacheHeight: 180,
                                fadeInDuration: Duration.zero,
                                fadeOutDuration: Duration.zero,
                                errorWidget: (_, __, ___) => const Icon(
                                  Icons.movie_outlined,
                                  color: Colors.white24,
                                  size: 36,
                                ),
                              )
                            else
                              const Icon(Icons.movie_outlined, color: Colors.white24, size: 36),
                            if (widget.isCompleted)
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: TVTheme.primary,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.check_rounded, size: 12, color: Colors.white),
                                      SizedBox(width: 3),
                                      Text(
                                        'WATCHED',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (ep.isUpcoming)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.red.shade900.withValues(alpha: 0.9),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'UNRELEASED',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.progress > 0.0 && !widget.isCompleted)
                              Positioned(
                                bottom: 0,
                                left: 0,
                                right: 0,
                                child: LinearProgressIndicator(
                                  value: widget.progress.clamp(0.0, 1.0),
                                  minHeight: 4,
                                  backgroundColor: Colors.black54,
                                  valueColor: const AlwaysStoppedAnimation<Color>(TVTheme.primary),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'E${ep.episodeNumber} • ${ep.name.isNotEmpty ? ep.name : "Episode ${ep.episodeNumber}"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (metaParts.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              metaParts.join(' • '),
                              style: const TextStyle(color: TVTheme.textSecondary, fontSize: 12),
                            ),
                          ],
                          if (ep.overview.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              ep.overview,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                                height: 1.35,
                              ),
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
        ),
        const SizedBox(width: 10),
        Focus(
          focusNode: widget.toggleFocusNode,
          onFocusChange: (f) => setState(() => _isToggleFocused = f),
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) {
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                widget.cardFocusNode.requestFocus();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                return KeyEventResult.handled;
              }
            }
            return TvShortcuts.handleKeyEvent(event, onActivate: widget.onToggleWatched);
          },
          child: GestureDetector(
            onTap: widget.onToggleWatched,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 112,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              decoration: BoxDecoration(
                color: widget.isCompleted
                    ? TVTheme.primary.withValues(alpha: 0.25)
                    : (_isToggleFocused ? TVTheme.surfaceElevated : TVTheme.surface),
                borderRadius: TVTheme.borderRadiusMd,
                border: Border.all(
                  color: _isToggleFocused
                      ? Colors.white
                      : (widget.isCompleted ? TVTheme.primary : Colors.white12),
                  width: _isToggleFocused ? 2.5 : 1.0,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.isCompleted ? Icons.check_circle_rounded : Icons.check_circle_outline,
                    color: widget.isCompleted ? TVTheme.primary : Colors.white70,
                    size: 22,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.isCompleted ? 'Watched' : 'Mark\nWatched',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
