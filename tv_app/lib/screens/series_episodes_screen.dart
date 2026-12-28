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
  static const int _chunkSize = 24;

  late final List<SeasonSummary> _orderedSeasons;
  final Map<int, TvSeason> _seasonCache = {};
  final Map<int, FocusNode> _seasonFocusNodes = {};
  final Map<int, FocusNode> _chunkFocusNodes = {};
  final Map<int, FocusNode> _episodeFocusNodes = {};
  final Map<int, FocusNode> _episodeToggleFocusNodes = {};
  final FocusNode _backFocusNode = FocusNode(debugLabel: 'episodes_back');
  final FocusNode _seasonToggleFocusNode = FocusNode(debugLabel: 'season_toggle_watched');
  final ScrollController _seasonScrollController = ScrollController();
  final ScrollController _chunkScrollController = ScrollController();
  final ScrollController _episodesScrollController = ScrollController();

  int _selectedSeasonNumber = 1;
  int _selectedChunk = 0;
  final Map<int, int> _lastFocusedEpisodeBySeason = {};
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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusSelectedSeason();
    });
  }

  @override
  void dispose() {
    for (final n in _seasonFocusNodes.values) {
      n.dispose();
    }
    for (final n in _chunkFocusNodes.values) {
      n.dispose();
    }
    for (final n in _episodeFocusNodes.values) {
      n.dispose();
    }
    for (final n in _episodeToggleFocusNodes.values) {
      n.dispose();
    }
    _backFocusNode.dispose();
    _seasonToggleFocusNode.dispose();
    _seasonScrollController.dispose();
    _chunkScrollController.dispose();
    _episodesScrollController.dispose();
    super.dispose();
  }

  FocusNode _getSeasonFocusNode(int seasonNum) =>
      _seasonFocusNodes.putIfAbsent(seasonNum, () => FocusNode(debugLabel: 'season_$seasonNum'));

  FocusNode _getChunkFocusNode(int chunkIdx) =>
      _chunkFocusNodes.putIfAbsent(chunkIdx, () => FocusNode(debugLabel: 'chunk_$chunkIdx'));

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

  Future<void> _loadSeason(int seasonNum, {bool focusFirstAfterLoad = false}) async {
    final cached = _seasonCache.containsKey(seasonNum);
    setState(() {
      _selectedSeasonNumber = seasonNum;
      _selectedChunk = 0;
      _isLoadingSeason = !cached;
    });
    if (_episodesScrollController.hasClients) _episodesScrollController.jumpTo(0);
    if (_chunkScrollController.hasClients) _chunkScrollController.jumpTo(0);
    if (cached) {
      if (focusFirstAfterLoad) {
        final loaded = _seasonCache[seasonNum];
        if (loaded != null && loaded.episodes.isNotEmpty) {
          _lastFocusedEpisodeBySeason[seasonNum] = loaded.episodes.first.episodeNumber;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusRightPane(loaded, preferFirst: true);
        });
      }
      return;
    }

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
      if (focusFirstAfterLoad && _selectedSeasonNumber == seasonNum) {
        if (season.episodes.isNotEmpty) {
          _lastFocusedEpisodeBySeason[seasonNum] = season.episodes.first.episodeNumber;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusRightPane(season, preferFirst: true);
        });
      }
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
    if (episode.isUpcoming || _isLaunchingPlayer) return;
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

  void _focusSelectedSeason() {
    final node = _getSeasonFocusNode(_selectedSeasonNumber);
    if (node.context != null) {
      node.requestFocus();
      return;
    }
    final idx = _orderedSeasons.indexWhere((s) => s.seasonNumber == _selectedSeasonNumber);
    if (idx >= 0 && _seasonScrollController.hasClients) {
      final offset = (idx * 72.0 - 72.0).clamp(0.0, _seasonScrollController.position.maxScrollExtent);
      _seasonScrollController.jumpTo(offset);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _getSeasonFocusNode(_selectedSeasonNumber).requestFocus();
      });
    }
  }

  List<TvEpisode> _visibleEpisodesFor(List<TvEpisode> episodes) {
    if (episodes.isEmpty) return const <TvEpisode>[];
    final totalChunks = (episodes.length / _chunkSize).ceil();
    final safeChunk = _selectedChunk.clamp(0, totalChunks - 1);
    final start = safeChunk * _chunkSize;
    final end = (start + _chunkSize).clamp(0, episodes.length);
    return episodes.sublist(start, end);
  }

  void _selectChunk(int chunkIdx, {bool focusEpisode = false, List<TvEpisode> episodes = const []}) {
    setState(() => _selectedChunk = chunkIdx);
    if (_episodesScrollController.hasClients) _episodesScrollController.jumpTo(0);
    if (focusEpisode && episodes.isNotEmpty) {
      final vis = _visibleEpisodesFor(episodes);
      if (vis.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _getEpisodeFocusNode(vis.first.episodeNumber).requestFocus();
        });
      }
    }
  }

  void _focusRightPane(TvSeason? season, {bool preferFirst = false}) {
    final episodes = season?.episodes ?? const <TvEpisode>[];
    final visible = _visibleEpisodesFor(episodes);
    if (visible.isNotEmpty) {
      final lastEpNum = preferFirst ? null : _lastFocusedEpisodeBySeason[_selectedSeasonNumber];
      final targetIdx = lastEpNum != null ? visible.indexWhere((e) => e.episodeNumber == lastEpNum) : 0;
      final resolvedIdx = targetIdx >= 0 ? targetIdx : 0;
      final targetEp = visible[resolvedIdx];
      final node = _getEpisodeFocusNode(targetEp.episodeNumber);
      if (node.context != null) {
        node.requestFocus();
        return;
      }
      if (_episodesScrollController.hasClients) {
        final offset = (resolvedIdx * 138.0 - 138.0).clamp(0.0, _episodesScrollController.position.maxScrollExtent);
        _episodesScrollController.jumpTo(offset);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _getEpisodeFocusNode(targetEp.episodeNumber).requestFocus();
        });
      }
    } else if (season != null && season.episodes.any((e) => !e.isUpcoming)) {
      _seasonToggleFocusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentSeason = _seasonCache[_selectedSeasonNumber];
    final episodes = currentSeason?.episodes ?? const <TvEpisode>[];
    final totalChunks = episodes.isEmpty ? 1 : (episodes.length / _chunkSize).ceil();
    final safeChunk = _selectedChunk.clamp(0, totalChunks - 1);
    final visibleEpisodes = _visibleEpisodesFor(episodes);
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
                    focusNode: _backFocusNode,
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    isPrimary: false,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    onPressed: () => Navigator.pop(context),
                    onKeyEvent: (_, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                          event.logicalKey == LogicalKeyboardKey.arrowUp) {
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                        if (_seasonToggleFocusNode.context != null) {
                          _seasonToggleFocusNode.requestFocus();
                        } else if (totalChunks > 1 && _getChunkFocusNode(safeChunk).context != null) {
                          _getChunkFocusNode(safeChunk).requestFocus();
                        } else {
                          _focusRightPane(currentSeason);
                        }
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                        _focusSelectedSeason();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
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
                          '${_orderedSeasons.length > 1 ? " • ${_orderedSeasons.length} seasons" : ""}'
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
                    SizedBox(
                      width: 260,
                      child: ListView.separated(
                        controller: _seasonScrollController,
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
                            isFirst: idx == 0,
                            isLast: idx == _orderedSeasons.length - 1,
                            label: s.name.isNotEmpty
                                ? s.name
                                : (s.seasonNumber == 0 ? 'Specials' : 'Season ${s.seasonNumber}'),
                            subtitle: total > 0 ? '$watched / $total watched' : '$watched watched',
                            isSelected: isSelected,
                            isAllWatched: allDone,
                            onUpFromFirst: () => _backFocusNode.requestFocus(),
                            onRight: () => _focusRightPane(currentSeason),
                            onPressed: () => _loadSeason(s.seasonNumber, focusFirstAfterLoad: true),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        currentSeason?.name.isNotEmpty == true
                                            ? currentSeason!.name
                                            : (_selectedSeasonNumber == 0
                                                ? 'Specials'
                                                : 'Season $_selectedSeasonNumber'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      '$watchedInSeason / ${episodes.length} watched',
                                      style: const TextStyle(color: TVTheme.textSecondary, fontSize: 14),
                                    ),
                                  ],
                                ),
                              ),
                              if (currentSeason != null && releasedCount > 0) ...[
                                const SizedBox(width: 12),
                                TvFocusButton(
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
                                  onKeyEvent: (_, event) {
                                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                                    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                                      _focusSelectedSeason();
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                      _backFocusNode.requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                                      if (totalChunks > 1) {
                                        _getChunkFocusNode(safeChunk).requestFocus();
                                      } else if (visibleEpisodes.isNotEmpty) {
                                        _getEpisodeFocusNode(visibleEpisodes.first.episodeNumber).requestFocus();
                                      }
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                ),
                              ],
                            ],
                          ),
                          if (totalChunks > 1 && !_isLoadingSeason) ...[
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 36,
                              child: ListView.separated(
                                controller: _chunkScrollController,
                                scrollDirection: Axis.horizontal,
                                itemCount: totalChunks,
                                separatorBuilder: (_, __) => const SizedBox(width: 8),
                                itemBuilder: (_, chunkIdx) {
                                  final startNum = chunkIdx * _chunkSize + 1;
                                  final endNum = ((chunkIdx + 1) * _chunkSize).clamp(1, episodes.length);
                                  return _EpisodeChunkChip(
                                    focusNode: _getChunkFocusNode(chunkIdx),
                                    label: '$startNum-$endNum',
                                    isSelected: chunkIdx == safeChunk,
                                    onTap: () => _selectChunk(chunkIdx),
                                    onLeft: chunkIdx == 0
                                        ? _focusSelectedSeason
                                        : () => _getChunkFocusNode(chunkIdx - 1).requestFocus(),
                                    onRight: chunkIdx < totalChunks - 1
                                        ? () => _getChunkFocusNode(chunkIdx + 1).requestFocus()
                                        : null,
                                    onUp: () {
                                      if (_seasonToggleFocusNode.context != null) {
                                        _seasonToggleFocusNode.requestFocus();
                                      } else {
                                        _backFocusNode.requestFocus();
                                      }
                                    },
                                    onDown: () {
                                      if (visibleEpisodes.isNotEmpty) {
                                        _getEpisodeFocusNode(visibleEpisodes.first.episodeNumber).requestFocus();
                                      }
                                    },
                                  );
                                },
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Expanded(
                            child: _isLoadingSeason
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      color: TVTheme.primary,
                                      strokeWidth: 3,
                                    ),
                                  )
                                : visibleEpisodes.isEmpty
                                    ? const Center(
                                        child: Text(
                                          'No episodes available for this season.',
                                          style: TextStyle(color: TVTheme.textSecondary),
                                        ),
                                      )
                                    : ListView.separated(
                                        controller: _episodesScrollController,
                                        itemCount: visibleEpisodes.length,
                                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                                        itemBuilder: (ctx, idx) {
                                          final ep = visibleEpisodes[idx];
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
                                            isFirst: idx == 0,
                                            isLast: idx == visibleEpisodes.length - 1,
                                            cardFocusNode: _getEpisodeFocusNode(ep.episodeNumber),
                                            toggleFocusNode:
                                                _getEpisodeToggleFocusNode(ep.episodeNumber),
                                            onLeftFromCard: _focusSelectedSeason,
                                            onFocused: () => _lastFocusedEpisodeBySeason[_selectedSeasonNumber] = ep.episodeNumber,
                                            onUpFromFirst: () {
                                              if (totalChunks > 1) {
                                                _getChunkFocusNode(safeChunk).requestFocus();
                                              } else if (_seasonToggleFocusNode.context != null) {
                                                _seasonToggleFocusNode.requestFocus();
                                              } else {
                                                _backFocusNode.requestFocus();
                                              }
                                            },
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
  final bool isFirst;
  final bool isLast;
  final String label;
  final String subtitle;
  final bool isSelected;
  final bool isAllWatched;
  final VoidCallback onUpFromFirst;
  final VoidCallback onRight;
  final VoidCallback onPressed;

  const _SeasonTile({
    required this.focusNode,
    this.autofocus = false,
    this.isFirst = false,
    this.isLast = false,
    required this.label,
    required this.subtitle,
    required this.isSelected,
    required this.isAllWatched,
    required this.onUpFromFirst,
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
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) return KeyEventResult.handled;
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            widget.onRight();
            return KeyEventResult.handled;
          }
          if (widget.isFirst && event.logicalKey == LogicalKeyboardKey.arrowUp) {
            widget.onUpFromFirst();
            return KeyEventResult.handled;
          }
          if (widget.isLast && event.logicalKey == LogicalKeyboardKey.arrowDown) {
            return KeyEventResult.handled;
          }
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

class _EpisodeChunkChip extends StatefulWidget {
  final FocusNode focusNode;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLeft;
  final VoidCallback? onRight;
  final VoidCallback onUp;
  final VoidCallback onDown;

  const _EpisodeChunkChip({
    required this.focusNode,
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.onLeft,
    this.onRight,
    required this.onUp,
    required this.onDown,
  });

  @override
  State<_EpisodeChunkChip> createState() => _EpisodeChunkChipState();
}

class _EpisodeChunkChipState extends State<_EpisodeChunkChip> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 160),
          );
        }
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (TvShortcuts.isActivateKey(event.logicalKey)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          widget.onLeft();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight?.call();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          widget.onDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? TVTheme.primary.withValues(alpha: 0.22)
                : (_isFocused ? TVTheme.surfaceElevated : TVTheme.surface),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: _isFocused
                  ? Colors.white
                  : (widget.isSelected ? TVTheme.primary : Colors.white12),
              width: _isFocused ? 2.0 : 1.0,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: (widget.isSelected || _isFocused) ? Colors.white : TVTheme.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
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
  final bool isFirst;
  final bool isLast;
  final FocusNode cardFocusNode;
  final FocusNode toggleFocusNode;
  final VoidCallback onLeftFromCard;
  final VoidCallback? onFocused;
  final VoidCallback onUpFromFirst;
  final VoidCallback onPlay;
  final VoidCallback onToggleWatched;

  const _EpisodeListRow({
    required this.episode,
    required this.isCompleted,
    required this.progress,
    this.isFirst = false,
    this.isLast = false,
    required this.cardFocusNode,
    required this.toggleFocusNode,
    required this.onLeftFromCard,
    this.onFocused,
    required this.onUpFromFirst,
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
                widget.onFocused?.call();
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
                  if (!ep.isUpcoming) widget.toggleFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                if (widget.isFirst && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  widget.onUpFromFirst();
                  return KeyEventResult.handled;
                }
                if (widget.isLast && event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  return KeyEventResult.handled;
                }
              }
              return TvShortcuts.handleKeyEvent(
                event,
                onActivate: () {
                  if (!ep.isUpcoming) widget.onPlay();
                },
              );
            },
            child: Opacity(
              opacity: ep.isUpcoming ? 0.65 : 1.0,
              child: GestureDetector(
                onTap: ep.isUpcoming ? null : widget.onPlay,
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
        ),
        const SizedBox(width: 10),
        if (!ep.isUpcoming)
          Focus(
            focusNode: widget.toggleFocusNode,
            onFocusChange: (f) {
              setState(() => _isToggleFocused = f);
              if (f) {
                widget.onFocused?.call();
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
                  widget.cardFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  return KeyEventResult.handled;
                }
                if (widget.isFirst && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  widget.onUpFromFirst();
                  return KeyEventResult.handled;
                }
                if (widget.isLast && event.logicalKey == LogicalKeyboardKey.arrowDown) {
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
          )
        else
          Container(
            width: 112,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            decoration: BoxDecoration(
              color: TVTheme.surface.withValues(alpha: 0.5),
              borderRadius: TVTheme.borderRadiusMd,
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.schedule_rounded, color: Colors.white38, size: 22),
                const SizedBox(height: 4),
                Text(
                  ep.formattedAirDate.isNotEmpty ? ep.formattedAirDate : 'Soon',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
