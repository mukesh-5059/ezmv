import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_core/shared_core.dart' hide SubtitleTrack;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../theme.dart';
import '../widgets/stream_selector_bottom_sheet.dart';
import '../widgets/subtitle_picker_sheet.dart';

class PlayerScreen extends StatefulWidget {
  final String? streamUrl;
  final Map<String, String>? headers;
  final List<SubtitleTrackInfo>? streamSubtitles;
  final String movieTitle;
  final String imdbId;
  final int? tmdbId;
  final String mediaType;
  final int? season;
  final int? episode;
  final String provider;
  final String quality;
  final int initialPositionSeconds;
  final String? posterPath;
  final String? backdropPath;
  final List<StreamSource>? availableStreams;
  final List<SeasonSummary>? seasons;
  final String? overview;
  final String? releaseDate;
  final double? ratingScore;
  final int? voteCount;
  final List<String>? genres;
  final String? originalLanguage;
  final int? runtimeMinutes;

  const PlayerScreen({
    super.key,
    this.streamUrl,
    this.headers,
    this.streamSubtitles,
    required this.movieTitle,
    required this.imdbId,
    this.tmdbId,
    this.mediaType = 'movie',
    this.season,
    this.episode,
    this.provider = '',
    this.quality = '',
    this.initialPositionSeconds = 0,
    this.posterPath,
    this.backdropPath,
    this.availableStreams,
    this.seasons,
    this.overview,
    this.releaseDate,
    this.ratingScore,
    this.voteCount,
    this.genres,
    this.originalLanguage,
    this.runtimeMinutes,
  });

  factory PlayerScreen.fromMap(Map<String, dynamic> map) {
    return PlayerScreen(
      streamUrl: map['streamUrl'] as String?,
      headers: (map['headers'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())),
      streamSubtitles: (map['streamSubtitles'] as List?)?.whereType<SubtitleTrackInfo>().toList(),
      movieTitle: map['movieTitle'] as String? ?? '',
      imdbId: map['imdbId'] as String? ?? '',
      tmdbId: (map['tmdbId'] as num?)?.toInt(),
      mediaType: map['mediaType'] as String? ?? 'movie',
      season: (map['season'] as num?)?.toInt(),
      episode: (map['episode'] as num?)?.toInt(),
      provider: map['provider'] as String? ?? '',
      quality: map['quality'] as String? ?? '',
      initialPositionSeconds: (map['initialPositionSeconds'] as num?)?.toInt() ?? 0,
      posterPath: map['posterPath'] as String?,
      backdropPath: map['backdropPath'] as String?,
      availableStreams: map['availableStreams'] as List<StreamSource>?,
      seasons: map['seasons'] as List<SeasonSummary>?,
      overview: map['overview'] as String?,
      releaseDate: map['releaseDate'] as String?,
      ratingScore: (map['ratingScore'] as num?)?.toDouble(),
      voteCount: (map['voteCount'] as num?)?.toInt(),
      genres: (map['genres'] as List?)?.map((e) => e.toString()).toList(),
      originalLanguage: map['originalLanguage'] as String?,
      runtimeMinutes: (map['runtimeMinutes'] as num?)?.toInt(),
    );
  }

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late Player _player;
  late VideoController _videoController;

  Timer? _progressSaveTimer;
  final List<StreamSubscription> _subscriptions = [];
  SourceOrchestrator? _orchestrator;
  String? _errorMessage;
  bool _isScrapingStreams = false;
  String _scrapeStatus = 'Finding best stream...';

  List<StreamSource> _availableStreams = [];
  late String _currentStreamUrl;
  late String _currentQuality;
  late String _currentProvider;
  Map<String, String>? _currentHeaders;
  late List<SubtitleTrackInfo> _currentStreamSubtitles;
  bool _isSwitchingStream = false;
  bool _isMediaLoaded = false;

  late String _currentTitle;
  int? _currentSeason;
  int? _currentEpisode;
  List<SeasonSummary> _seasons = [];

  List<SubtitleTrackInfo> _backendSubtitles = [];
  List<SubtitleTrackInfo> _embeddedSubtitles = [];
  List<SubtitleTrackInfo> _subtitles = [];
  SubtitleTrackInfo? _selectedSubtitle;
  String _preferredSubLang = 'English';
  bool _subtitlesDisabledByUser = false;
  bool _isLoadingSubtitles = false;
  double _subtitleFontSize = 24.0;
  double _subtitleDelaySeconds = 0.0;
  bool _isSpeedingUp = false;
  final BoxFit _fitMode = BoxFit.contain;
  final double _playbackRate = 1.0;

  Duration? _pendingResumePosition;
  bool _isResumeSeekDispatched = false;
  int _resumeSeekAttempts = 0;
  Timer? _resumeSafetyTimer;

  bool _episodesDrawerOpen = false;
  int _drawerSeasonNum = 1;
  TvSeason? _drawerSeason;
  bool _loadingDrawerSeason = false;
  Map<String, EpisodeProgressRecord> _episodeProgress = {};

  bool get _isTv => widget.mediaType == 'tv';

  Map<String, String> get _requestHeaders {
    return {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      if (_currentHeaders != null) ..._currentHeaders!,
    };
  }

  MovieSummary get _mediaSummary => MovieSummary(
        imdbId: widget.imdbId,
        tmdbId: widget.tmdbId,
        title: widget.movieTitle.split(RegExp(r'\s+S\d+E\d+')).first,
        overview: widget.overview ?? '',
        releaseDate: widget.releaseDate ?? '',
        posterPath: widget.posterPath ?? '',
        backdropPath: widget.backdropPath ?? '',
        ratingScore: widget.ratingScore ?? 0.0,
        voteCount: widget.voteCount ?? 0,
        mediaType: widget.mediaType,
        genres: (widget.genres ?? []).map((g) => Genre(slug: g.toLowerCase(), name: g)).toList(),
        originalLanguage: widget.originalLanguage,
        runtime: widget.runtimeMinutes,
      );

  @override
  void initState() {
    super.initState();
    _currentStreamUrl = widget.streamUrl ?? '';
    _currentQuality = widget.quality;
    _currentProvider = widget.provider;
    _currentHeaders = widget.headers;
    _currentStreamSubtitles = widget.streamSubtitles ?? const [];
    _availableStreams = widget.availableStreams ?? [];
    _currentTitle = widget.movieTitle;
    _currentSeason = widget.season;
    _currentEpisode = widget.episode;
    _seasons = widget.seasons ?? [];
    _drawerSeasonNum = widget.season ?? (_seasons.isNotEmpty ? _seasons.first.seasonNumber : 1);

    if (widget.initialPositionSeconds > 0) {
      _pendingResumePosition = Duration(seconds: widget.initialPositionSeconds);
    }

    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    _initPlayerInstance();
    if (_isTv && widget.tmdbId != null && widget.tmdbId! > 0) {
      _ensureSeasonsLoaded();
      _loadDrawerSeason(_drawerSeasonNum);
      _refreshEpisodeProgress();
    }
  }

  Future<void> _ensureSeasonsLoaded() async {
    if (_seasons.isNotEmpty || widget.tmdbId == null) return;
    try {
      final details = await ApiClient.instance.getMovieDetails('tv', widget.tmdbId, initialMovie: _mediaSummary);
      if (mounted && details.seasons.isNotEmpty) {
        setState(() => _seasons = details.seasons);
      }
    } catch (_) {}
  }

  void _configureHardwareAndBuffer(Player? p) {
    try {
      final platform = p?.platform as dynamic;
      platform?.setProperty('audio-channels', 'auto-safe');
      platform?.setProperty('network-timeout', '45');
      platform?.setProperty(
        'demuxer-lavf-o',
        'reconnect=1,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx,reconnect_delay_max=10',
      );
      platform?.setProperty(
        'stream-lavf-o',
        'reconnect=1,reconnect_on_network_error=1,reconnect_delay_max=10',
      );
      platform?.setProperty('demuxer-readahead-secs', '30');
      platform?.setProperty('demuxer-max-bytes', '64MiB');
      platform?.setProperty('demuxer-max-back-bytes', '32MiB');
    } catch (_) {}
  }

  void _initPlayerInstance() {
    _player = Player(
      configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024),
    );
    _configureHardwareAndBuffer(_player);

    _videoController = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(enableHardwareAcceleration: true),
    );

    _attachPlayerListeners();
    _loadInitialSubtitleSettings();
    _loadSubtitlesAsync();
    _progressSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());

    if (_currentStreamUrl.isNotEmpty) {
      _openCurrentStream();
    } else {
      _resolveAndAutoPlay();
    }
  }

  Future<void> _resolveAndAutoPlay({
    int? overrideSeason,
    int? overrideEpisode,
    String? overrideTitle,
    int? overrideResumeSeconds,
    bool resetEpisodeData = false,
  }) async {
    _orchestrator?.cancel();
    if (!mounted) return;

    if (resetEpisodeData) {
      _saveProgress();
      await _player.pause();
      await _player.stop();
    }

    setState(() {
      _isScrapingStreams = true;
      _scrapeStatus = 'Connecting to scrapers...';
      _errorMessage = null;
      _availableStreams = [];
      if (overrideSeason != null) _currentSeason = overrideSeason;
      if (overrideEpisode != null) _currentEpisode = overrideEpisode;
      if (overrideTitle != null) _currentTitle = overrideTitle;
      if (overrideResumeSeconds != null) {
        _pendingResumePosition = overrideResumeSeconds > 0 ? Duration(seconds: overrideResumeSeconds) : null;
        _isResumeSeekDispatched = false;
        _resumeSeekAttempts = 0;
      }
      if (resetEpisodeData) {
        _backendSubtitles = [];
        _embeddedSubtitles = [];
        _selectedSubtitle = null;
        _subtitlesDisabledByUser = false;
      }
    });

    if (resetEpisodeData) {
      _loadInitialSubtitleSettings();
      _loadSubtitlesAsync();
      _refreshEpisodeProgress();
    }

    try {
      final orchestrator = await SourceOrchestrator.createRemoteOrchestrator();
      _orchestrator = orchestrator;
      final summary = _mediaSummary;
      final target = MediaScrapeTarget(
        imdbId: widget.imdbId,
        title: summary.title,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        genres: summary.genres.map((g) => g.name).toList(),
        originalLanguage: summary.originalLanguage,
      );

      var streams = await orchestrator.scrapeWithBackendFallback(
        target: target,
        onProgress: (status) {
          if (mounted) setState(() => _scrapeStatus = status);
        },
      );

      if (!mounted) return;
      if (streams.isEmpty) {
        setState(() {
          _isScrapingStreams = false;
          _errorMessage = 'No active streams found for this title.';
        });
        return;
      }

      if (streams.every((s) => s.headroomRatio == null)) {
        setState(() => _scrapeStatus = 'Ranking ${streams.length} streams by speed & quality...');
        try {
          final ranked = await StreamRanker.rankStreams(
            streams,
            runtimeMinutes: widget.runtimeMinutes,
            onProgress: (msg, _, __) {
              if (mounted) setState(() => _scrapeStatus = msg);
            },
          );
          streams = [
            ranked.topStream,
            ...ranked.fallbackStreams,
            ...ranked.unprobedStreams,
            ...ranked.failedStreams,
          ];
        } catch (_) {}
      }

      if (!mounted) return;
      final optimal = streams.firstWhere((s) => !s.isFailed, orElse: () => streams.first);
      setState(() {
        _availableStreams = streams;
        _currentStreamUrl = optimal.url;
        _currentQuality = optimal.quality;
        _currentProvider = optimal.provider;
        _currentHeaders = optimal.headers;
        _currentStreamSubtitles = optimal.subtitles;
        if (!_subtitlesDisabledByUser) _selectedSubtitle = null;
        _isMediaLoaded = false;
        _isScrapingStreams = false;
      });

      _rebuildMergedSubtitles(tryAutoSelect: !_subtitlesDisabledByUser);
      await _openCurrentStream();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isScrapingStreams = false;
        _errorMessage = 'Could not load streams: $e';
      });
    }
  }

  void _attachPlayerListeners() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();

    Timer? errorDebounceTimer;
    _subscriptions.add(_player.stream.error.listen((error) {
      if (!mounted || error.isEmpty || _isScrapingStreams) return;
      errorDebounceTimer?.cancel();
      errorDebounceTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted && !_isScrapingStreams && !_player.state.playing && _player.state.buffering) {
          setState(() => _errorMessage = error);
        }
      });
    }));

    _subscriptions.add(_player.stream.tracks.listen((tracks) {
      final embedded = tracks.subtitle
          .where((t) => t.id != 'no' && t.id != 'auto')
          .map((t) => SubtitleTrackInfo(
                id: t.id,
                name: t.title?.isNotEmpty == true ? t.title! : (t.language ?? 'Embedded Track'),
                language: t.language ?? 'und',
                url: '',
              ))
          .toList();

      if (!mounted) return;
      _embeddedSubtitles = embedded;
      _rebuildMergedSubtitles(tryAutoSelect: _selectedSubtitle == null && !_subtitlesDisabledByUser);
    }));

    _subscriptions.add(_player.stream.duration.listen((dur) {
      if (dur > Duration.zero) {
        _onMediaReady();
        if (_pendingResumePosition != null && !_isResumeSeekDispatched) {
          _checkAndTriggerResumeSeek(dur);
        }
      }
    }));

    _subscriptions.add(_player.stream.playing.listen((playing) {
      if (playing && _player.state.duration > Duration.zero) _onMediaReady();
    }));

    _subscriptions.add(_player.stream.position.listen((pos) {
      if (_pendingResumePosition != null && !_isResumeSeekDispatched) {
        final dur = _player.state.duration;
        if (dur > Duration.zero) _checkAndTriggerResumeSeek(dur);
      }
      if (_pendingResumePosition != null && _isResumeSeekDispatched) {
        final diff = (pos - _pendingResumePosition!).inSeconds.abs();
        if (diff <= 5) {
          _pendingResumePosition = null;
          _isResumeSeekDispatched = false;
        }
      }
    }));
  }

  void _checkAndTriggerResumeSeek(Duration dur) {
    if (_pendingResumePosition == null || _isResumeSeekDispatched) return;
    final target = _pendingResumePosition!;
    if (target <= Duration.zero || target >= dur) {
      _pendingResumePosition = null;
      return;
    }

    _isResumeSeekDispatched = true;
    _resumeSeekAttempts++;
    _player.seek(target);

    _resumeSafetyTimer?.cancel();
    _resumeSafetyTimer = Timer(const Duration(milliseconds: 1500), () {
      if (_pendingResumePosition != null && _resumeSeekAttempts < 4) {
        _isResumeSeekDispatched = false;
        final currentDur = _player.state.duration;
        if (currentDur > Duration.zero) _checkAndTriggerResumeSeek(currentDur);
      }
    });
  }

  Future<void> _openCurrentStream() async {
    if (_currentStreamUrl.isEmpty) return;
    _isMediaLoaded = false;
    try {
      await _player.open(
        Media(_currentStreamUrl, httpHeaders: _requestHeaders, start: _pendingResumePosition),
        play: true,
      );
    } catch (e) {
      if (mounted) setState(() => _errorMessage = e.toString());
    }
  }

  Future<void> _switchStream(StreamSource newStream) async {
    if (_isSwitchingStream) return;
    _isSwitchingStream = true;

    _saveProgress();
    final resumeTarget = _player.state.position > Duration.zero ? _player.state.position : _pendingResumePosition;

    try {
      _resumeSafetyTimer?.cancel();
      for (final s in _subscriptions) {
        s.cancel();
      }
      _subscriptions.clear();

      await _player.pause();
      await _player.stop();
      await _player.dispose();

      _pendingResumePosition = resumeTarget;
      _isResumeSeekDispatched = false;
      _resumeSeekAttempts = 0;

      final newPlayer = Player(
        configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024),
      );
      _configureHardwareAndBuffer(newPlayer);
      final newController = VideoController(
        newPlayer,
        configuration: const VideoControllerConfiguration(enableHardwareAcceleration: true),
      );

      setState(() {
        _player = newPlayer;
        _videoController = newController;
        _currentStreamUrl = newStream.url;
        _currentQuality = newStream.quality;
        _currentProvider = newStream.provider;
        _currentHeaders = newStream.headers;
        _currentStreamSubtitles = newStream.subtitles;
        _embeddedSubtitles = [];
        _selectedSubtitle = null;
        _subtitlesDisabledByUser = false;
        _isMediaLoaded = false;
        _isScrapingStreams = false;
        _errorMessage = null;
      });

      _attachPlayerListeners();
      _rebuildMergedSubtitles(tryAutoSelect: true);

      await newPlayer.open(
        Media(newStream.url, httpHeaders: _requestHeaders, start: resumeTarget),
        play: true,
      );
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Switch stream error: $e');
    } finally {
      _isSwitchingStream = false;
    }
  }

  Future<void> _loadInitialSubtitleSettings() async {
    final prefLang = await AppSettingsService.instance.getPreferredSubtitleLanguage();
    final savedFontSize = await StorageService.instance.getSubtitleFontSize(defaultSize: 24.0);
    final savedDelay = await StorageService.instance.getSubtitleDelay(
      widget.imdbId,
      mediaType: widget.mediaType,
      season: _currentSeason,
      episode: _currentEpisode,
    );
    if (!mounted) return;
    setState(() {
      _preferredSubLang = prefLang;
      _subtitleFontSize = savedFontSize.clamp(16.0, 48.0);
      _subtitleDelaySeconds = savedDelay;
    });
    if (savedDelay != 0.0) {
      try {
        (_player.platform as dynamic)?.setProperty('sub-delay', savedDelay.toStringAsFixed(3));
      } catch (_) {}
    }
  }

  Future<void> _loadSubtitlesAsync() async {
    if (!mounted) return;
    setState(() => _isLoadingSubtitles = true);
    try {
      final prefLang = await AppSettingsService.instance.getPreferredSubtitleLanguage();
      final tracks = await ApiClient.instance.getSubtitles(
        widget.mediaType,
        widget.imdbId,
        season: _currentSeason,
        episode: _currentEpisode,
      );
      if (!mounted) return;

      setState(() {
        _preferredSubLang = prefLang;
        _backendSubtitles = tracks;
        _isLoadingSubtitles = false;
      });
      _rebuildMergedSubtitles(tryAutoSelect: !_subtitlesDisabledByUser && _selectedSubtitle == null);
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingSubtitles = false);
        _rebuildMergedSubtitles(tryAutoSelect: !_subtitlesDisabledByUser && _selectedSubtitle == null);
      }
    }
  }

  void _rebuildMergedSubtitles({bool tryAutoSelect = false}) {
    final merged = SubtitleTrackInfo.mergeAndPrioritize(
      streamSubtitles: _currentStreamSubtitles,
      embeddedSubtitles: _embeddedSubtitles,
      backendSubtitles: _backendSubtitles,
      preferredLanguage: _preferredSubLang,
    );

    SubtitleTrackInfo? autoTrack;
    if (tryAutoSelect && _preferredSubLang.trim().toLowerCase() != 'off') {
      for (final track in merged) {
        if (track.matchesLanguage(_preferredSubLang)) {
          autoTrack = track;
          break;
        }
      }
    }

    setState(() => _subtitles = merged);
    if (autoTrack != null) _applySubtitleTrack(autoTrack);
  }

  void _applySubtitleFontAndDelay() {
    try {
      final platform = _player.platform as dynamic;
      platform?.setProperty('sub-font-size', _subtitleFontSize.toStringAsFixed(0));
      if (_subtitleDelaySeconds != 0.0) {
        platform?.setProperty('sub-delay', _subtitleDelaySeconds.toStringAsFixed(3));
      }
    } catch (_) {}
  }

  void _onMediaReady() {
    if (_isMediaLoaded || _currentStreamUrl.isEmpty || _isScrapingStreams) return;
    _isMediaLoaded = true;
    _applySubtitleFontAndDelay();
    if (_subtitlesDisabledByUser) return;
    if (_selectedSubtitle != null) {
      _applySubtitleTrack(_selectedSubtitle!);
    } else {
      _rebuildMergedSubtitles(tryAutoSelect: true);
    }
  }

  Future<void> _applySubtitleTrack(SubtitleTrackInfo track) async {
    setState(() {
      _selectedSubtitle = track;
      _subtitlesDisabledByUser = false;
    });
    if (!_isMediaLoaded || _currentStreamUrl.isEmpty) return;
    if (track.isExternal && track.url.isNotEmpty) {
      await _player.setSubtitleTrack(SubtitleTrack.uri(track.url, title: track.name, language: track.language));
    } else if (track.id != null) {
      await _player.setSubtitleTrack(SubtitleTrack(track.id!, track.name, track.language));
    }
  }

  Future<void> _disableSubtitles() async {
    setState(() {
      _selectedSubtitle = null;
      _subtitlesDisabledByUser = true;
    });
    await _player.setSubtitleTrack(SubtitleTrack.no());
  }

  void _saveProgress() {
    if (_isScrapingStreams || _currentStreamUrl.isEmpty) return;
    final pos = _player.state.position;
    final dur = _player.state.duration;
    if (dur.inSeconds <= 30) return;

    final entry = ContinueWatchingEntry(
      imdbId: widget.imdbId,
      tmdbId: widget.tmdbId,
      title: _mediaSummary.title,
      posterPath: widget.posterPath,
      backdropPath: widget.backdropPath,
      mediaType: widget.mediaType,
      season: _currentSeason,
      episode: _currentEpisode,
      positionMs: pos.inMilliseconds,
      durationMs: dur.inMilliseconds,
      updatedAt: DateTime.now(),
      overview: widget.overview,
      releaseDate: widget.releaseDate,
      ratingScore: widget.ratingScore,
      voteCount: widget.voteCount,
      genres: widget.genres,
      originalLanguage: widget.originalLanguage,
    );

    final progressRatio = pos.inMilliseconds / dur.inMilliseconds;
    if (progressRatio >= 0.92) StorageService.instance.markCompleted(entry);

    if (progressRatio >= 0.98 || (dur.inSeconds - pos.inSeconds) <= 30) {
      StorageService.instance.removeContinueWatching(widget.imdbId, tmdbId: widget.tmdbId);
    } else if (pos.inSeconds > 15) {
      StorageService.instance.saveContinueWatching(entry);
    }
  }

  Future<void> _loadDrawerSeason(int seasonNum) async {
    final tmdb = widget.tmdbId;
    if (tmdb == null || tmdb <= 0) return;
    setState(() {
      _drawerSeasonNum = seasonNum;
      _loadingDrawerSeason = true;
    });
    try {
      final season = await ApiClient.instance.getTvSeason(tmdb, seasonNum);
      if (mounted) {
        setState(() {
          _drawerSeason = season;
          _loadingDrawerSeason = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDrawerSeason = false);
    }
  }

  Future<void> _refreshEpisodeProgress() async {
    if (!_isTv) return;
    final epMap = await StorageService.instance.getShowEpisodeProgressMap(
      widget.imdbId,
      tmdbId: widget.tmdbId,
    );
    if (mounted) setState(() => _episodeProgress = epMap);
  }

  Future<void> _selectEpisode(int seasonNum, TvEpisode ep) async {
    if (ep.isUpcoming) return;
    setState(() => _episodesDrawerOpen = false);

    final summary = _mediaSummary;
    final epTitle = '${summary.title} S${seasonNum}E${ep.episodeNumber}: ${ep.name}';
    final rec = await StorageService.instance.getEpisodeProgress(
      widget.imdbId,
      season: seasonNum,
      episode: ep.episodeNumber,
      tmdbId: widget.tmdbId,
    );
    final resumeSec = (rec != null && !rec.isCompleted && rec.positionMs >= 15000)
        ? (rec.positionMs ~/ 1000)
        : 0;

    if (!mounted) return;
    await _resolveAndAutoPlay(
      overrideSeason: seasonNum,
      overrideEpisode: ep.episodeNumber,
      overrideTitle: epTitle,
      overrideResumeSeconds: resumeSec,
      resetEpisodeData: true,
    );
  }

  TvEpisode? get _nextReleasedEpisode {
    final season = _drawerSeason;
    if (!_isTv || season == null || _currentSeason != season.seasonNumber || _currentEpisode == null) {
      return null;
    }
    for (final ep in season.episodes) {
      if (ep.episodeNumber > _currentEpisode! && !ep.isUpcoming) return ep;
    }
    return null;
  }

  Future<void> _openSubtitleSheet() async {
    final result = await SubtitlePickerSheet.show(
      context: context,
      subtitles: _subtitles,
      selectedSubtitle: _selectedSubtitle,
      isLoading: _isLoadingSubtitles,
      initialFontSize: _subtitleFontSize,
      initialDelaySeconds: _subtitleDelaySeconds,
      onFontSizeChanged: (size) async {
        setState(() => _subtitleFontSize = size);
        await StorageService.instance.setSubtitleFontSize(size);
        try {
          (_player.platform as dynamic)?.setProperty('sub-font-size', size.toStringAsFixed(0));
        } catch (_) {}
      },
      onDelayChanged: (delay) async {
        setState(() => _subtitleDelaySeconds = delay);
        await StorageService.instance.setSubtitleDelay(
          widget.imdbId,
          delay,
          mediaType: widget.mediaType,
          season: _currentSeason,
          episode: _currentEpisode,
        );
        try {
          (_player.platform as dynamic)?.setProperty('sub-delay', delay.toStringAsFixed(3));
        } catch (_) {}
      },
    );

    if (result == null) return;
    if (result.isOff) {
      _disableSubtitles();
    } else if (result.track != null) {
      _applySubtitleTrack(result.track!);
    }
  }

  Future<void> _openAudioTrackPicker() async {
    final audioTracks = _player.state.tracks.audio;
    if (audioTracks.isEmpty) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 440),
      builder: (ctx) => Material(
        color: MobileTheme.rail,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          side: BorderSide(color: MobileTheme.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Audio Tracks', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              const Divider(color: MobileTheme.borderSubtle, height: 20),
              ...audioTracks.map((t) {
                final isSelected = _player.state.track.audio.id == t.id;
                final label = t.title?.isNotEmpty == true
                    ? t.title!
                    : (t.language?.isNotEmpty == true ? t.language!.toUpperCase() : 'Track ${t.id}');
                return ListTile(
                  dense: true,
                  title: Text(label, style: TextStyle(color: isSelected ? MobileTheme.accent : Colors.white)),
                  trailing: isSelected ? const Icon(Icons.check_rounded, color: MobileTheme.accent, size: 18) : null,
                  onTap: () {
                    _player.setAudioTrack(t);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSourcePicker() async {
    final selected = await StreamSelectorBottomSheet.show(
      context: context,
      movie: _mediaSummary,
      title: _currentTitle,
      mediaType: widget.mediaType,
      season: _currentSeason,
      episode: _currentEpisode,
      initialStreams: _availableStreams.isNotEmpty ? _availableStreams : null,
    );
    if (selected != null && mounted) _switchStream(selected);
  }

  @override
  void dispose() {
    _orchestrator?.cancel();
    _resumeSafetyTimer?.cancel();
    _saveProgress();
    _progressSaveTimer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _player.dispose();

    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nextEp = _nextReleasedEpisode;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          MaterialVideoControlsTheme(
            normal: MaterialVideoControlsThemeData(
              volumeGesture: true,
              brightnessGesture: true,
              seekGesture: true,
              seekOnDoubleTap: true,
              topButtonBar: _buildTopBar(nextEp),
            ),
            fullscreen: MaterialVideoControlsThemeData(
              volumeGesture: true,
              brightnessGesture: true,
              seekGesture: true,
              seekOnDoubleTap: true,
              topButtonBar: _buildTopBar(nextEp),
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPressStart: (_) {
                if (_player.state.playing) {
                  _player.setRate(2.0);
                  setState(() => _isSpeedingUp = true);
                }
              },
              onLongPressEnd: (_) {
                if (_isSpeedingUp) {
                  _player.setRate(_playbackRate);
                  setState(() => _isSpeedingUp = false);
                }
              },
              onLongPressCancel: () {
                if (_isSpeedingUp) {
                  _player.setRate(_playbackRate);
                  setState(() => _isSpeedingUp = false);
                }
              },
              child: Video(
                controller: _videoController,
                controls: MaterialVideoControls,
                fit: _fitMode,
              ),
            ),
          ),
          if (_isScrapingStreams) _buildScrapingOverlay(),
          if (_isSpeedingUp)
            Positioned(
              top: 54,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white24, width: 0.8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fast_forward_rounded, color: Colors.white, size: 16),
                      SizedBox(width: 6),
                      Text(
                        '2X Speed',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_errorMessage != null && !_isScrapingStreams)
            Center(
              child: Container(
                padding: const EdgeInsets.all(20),
                margin: const EdgeInsets.all(24),
                constraints: const BoxConstraints(maxWidth: 440),
                decoration: BoxDecoration(
                  color: MobileTheme.rail,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: MobileTheme.accent),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: MobileTheme.accent, size: 36),
                    const SizedBox(height: 10),
                    const Text('Playback Error', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12)),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: _openSourcePicker,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: MobileTheme.borderStrong),
                          ),
                          child: const Text('Sources'),
                        ),
                        OutlinedButton(
                          onPressed: _resolveAndAutoPlay,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: MobileTheme.borderStrong),
                          ),
                          child: const Text('Retry'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
                          child: const Text('Go Back'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (_episodesDrawerOpen) _buildEpisodesDrawer(),
        ],
      ),
    );
  }

  Widget _buildScrapingOverlay() {
    final backdropUrl = _mediaSummary.backdropUrl;
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (backdropUrl.isNotEmpty)
            Opacity(
              opacity: 0.25,
              child: Image.network(backdropUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
          Container(color: Colors.black.withValues(alpha: 0.65)),
          Positioned(
            top: 12,
            left: 12,
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(color: MobileTheme.accent, strokeWidth: 3),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _currentTitle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _scrapeStatus,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _openSourcePicker,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: MobileTheme.borderStrong),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Pick Source Manually', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildTopBar(TvEpisode? nextEp) {
    final sourceLabel = _currentQuality.isNotEmpty
        ? (_currentProvider.isNotEmpty ? '$_currentQuality · $_currentProvider' : _currentQuality)
        : 'Sources';

    return [
      IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        onPressed: () => Navigator.pop(context),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          _currentTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
        ),
      ),
      if (nextEp != null)
        TextButton.icon(
          onPressed: () => _selectEpisode(_currentSeason!, nextEp),
          icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 18),
          label: Text('S${_currentSeason}E${nextEp.episodeNumber}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
          style: TextButton.styleFrom(
            backgroundColor: MobileTheme.surfaceElevated.withValues(alpha: 0.85),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          ),
        ),
      InkWell(
        onTap: _openSourcePicker,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: _currentQuality.isNotEmpty
                ? MobileTheme.accent.withValues(alpha: 0.2)
                : MobileTheme.surfaceElevated.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _currentQuality.isNotEmpty ? MobileTheme.accent : MobileTheme.borderStrong,
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.tune_rounded, size: 14, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                sourceLabel,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
      if (_isTv)
        IconButton(
          icon: const Icon(Icons.playlist_play_rounded, color: Colors.white),
          tooltip: 'Episodes',
          onPressed: () {
            setState(() => _episodesDrawerOpen = true);
            _refreshEpisodeProgress();
            if (_drawerSeason == null) _loadDrawerSeason(_drawerSeasonNum);
          },
        ),
      IconButton(
        icon: const Icon(Icons.audiotrack_rounded, color: Colors.white),
        tooltip: 'Audio Tracks',
        onPressed: _openAudioTrackPicker,
      ),
      IconButton(
        icon: Icon(
          _selectedSubtitle != null ? Icons.subtitles_rounded : Icons.subtitles_outlined,
          color: _selectedSubtitle != null ? MobileTheme.accent : Colors.white,
        ),
        tooltip: 'Subtitles',
        onPressed: _openSubtitleSheet,
      ),
    ];
  }

  Widget _buildEpisodesDrawer() {
    final seasons = _seasons;
    final drawerWidth = (MediaQuery.sizeOf(context).width * 0.44).clamp(320.0, 420.0);

    return Positioned.fill(
      child: Stack(
        children: [
          GestureDetector(
            onTap: () => setState(() => _episodesDrawerOpen = false),
            child: Container(color: Colors.black.withValues(alpha: 0.55)),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: MobileTheme.rail,
              child: Container(
                width: drawerWidth,
                height: double.infinity,
                decoration: const BoxDecoration(
                  color: MobileTheme.rail,
                  border: Border(left: BorderSide(color: MobileTheme.borderSubtle)),
                ),
                child: Column(
                  children: [
                    Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: MobileTheme.borderSubtle)),
                      ),
                      child: Row(
                        children: [
                          const Text('Episodes', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, color: MobileTheme.textSecondary, size: 20),
                            onPressed: () => setState(() => _episodesDrawerOpen = false),
                          ),
                        ],
                      ),
                    ),
                    if (seasons.length > 1)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: MobileTheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: MobileTheme.borderSubtle),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: seasons.any((s) => s.seasonNumber == _drawerSeasonNum)
                                  ? _drawerSeasonNum
                                  : seasons.first.seasonNumber,
                              isExpanded: true,
                              dropdownColor: MobileTheme.surfaceElevated,
                              style: const TextStyle(fontFamily: MobileTheme.fontFamily, color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                              items: seasons
                                  .map((s) => DropdownMenuItem(
                                        value: s.seasonNumber,
                                        child: Text(s.name.isNotEmpty ? s.name : 'Season ${s.seasonNumber}', overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) _loadDrawerSeason(val);
                              },
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: _loadingDrawerSeason
                          ? const Center(child: CircularProgressIndicator(color: MobileTheme.accent))
                          : _drawerSeason == null || _drawerSeason!.episodes.isEmpty
                              ? const Center(child: Text('No episodes available', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 13)))
                              : ListView.separated(
                                  padding: const EdgeInsets.all(12),
                                  itemCount: _drawerSeason!.episodes.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                                  itemBuilder: (_, idx) {
                                    final ep = _drawerSeason!.episodes[idx];
                                    final active = _currentSeason == _drawerSeasonNum && _currentEpisode == ep.episodeNumber;
                                    final prog = _episodeProgress['$_drawerSeasonNum:${ep.episodeNumber}'];
                                    final watched = prog?.isCompleted == true;
                                    final ratio = (!watched && prog != null && prog.durationMs > 0)
                                        ? (prog.positionMs / prog.durationMs).clamp(0.0, 1.0)
                                        : 0.0;

                                    return InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: ep.isUpcoming ? null : () => _selectEpisode(_drawerSeasonNum, ep),
                                      child: Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: active ? MobileTheme.accent.withValues(alpha: 0.14) : MobileTheme.surface,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Text('E${ep.episodeNumber}', style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11.5, fontWeight: FontWeight.bold)),
                                                      const SizedBox(width: 6),
                                                      Expanded(
                                                        child: Text(
                                                          ep.name.isNotEmpty ? ep.name : 'Episode ${ep.episodeNumber}',
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  if (ratio > 0) ...[
                                                    const SizedBox(height: 6),
                                                    LinearProgressIndicator(
                                                      value: ratio,
                                                      minHeight: 2.5,
                                                      backgroundColor: MobileTheme.borderSubtle,
                                                      color: MobileTheme.accent,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (watched)
                                              const Icon(Icons.check_circle_rounded, color: MobileTheme.accent, size: 16)
                                            else if (active)
                                              const Icon(Icons.play_arrow_rounded, color: MobileTheme.accent, size: 18)
                                            else if (ep.isUpcoming)
                                              const Text('Soon', style: TextStyle(color: Colors.amber, fontSize: 11)),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
