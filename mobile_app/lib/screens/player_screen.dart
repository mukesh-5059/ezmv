import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_core/shared_core.dart' hide SubtitleTrack;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../theme.dart';
import '../widgets/player_drawers.dart';

Future<void> applyAppPreferredOrientations({bool? isTablet}) {
  bool? tablet = isTablet;
  if (tablet == null) {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty || views.first.devicePixelRatio <= 0 || views.first.physicalSize == Size.zero) return Future.value();
    tablet = (views.first.physicalSize / views.first.devicePixelRatio).shortestSide >= 600;
  }
  debugPrint('[ORIENTATION] applyAppPreferredOrientations isTablet=$tablet');
  return SystemChrome.setPreferredOrientations(tablet
      ? const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]
      : const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
}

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
  final ValueNotifier<String> _scrapeStatus = ValueNotifier('Finding best stream...');

  final ValueNotifier<List<StreamSource>> _availableStreams = ValueNotifier(const []);
  late String _currentStreamUrl;
  late String _currentQuality;
  late String _currentProvider;
  Map<String, String>? _currentHeaders;
  late List<SubtitleTrackInfo> _currentStreamSubtitles;
  bool _isSwitchingStream = false;
  bool _isMediaLoaded = false;
  int _playerEpoch = 0;
  bool _surfaceAttachedForCurrentPlayer = false;

  late String _currentTitle;
  int? _currentSeason;
  int? _currentEpisode;
  List<SeasonSummary> _seasons = [];

  List<SubtitleTrackInfo> _backendSubtitles = [];
  List<SubtitleTrackInfo> _embeddedSubtitles = [];
  List<SubtitleTrackInfo> _subtitles = [];
  SubtitleTrackInfo? _selectedSubtitle;
  SavedSubtitlePreference? _savedSubPref;
  String _preferredSubLang = 'English';
  String _preferredAudioLang = 'Tamil';
  bool _subtitlesDisabledByUser = false;
  bool _autoAudioSelectedForCurrentMedia = false;
  bool _userManuallySelectedAudio = false;
  bool _isLoadingSubtitles = false;
  double _subtitleFontSize = 22.0;
  double _subtitleDelaySeconds = 0.0;
  bool _isSpeedingUp = false;
  bool _useSoftwareVideoFallback = false;
  bool _triedSoftwareFallbackForCurrentUrl = false;
  final BoxFit _fitMode = BoxFit.contain;
  final double _playbackRate = 1.0;

  Duration? _pendingResumePosition;
  Duration? _recentResumeTarget;
  bool _isResumeSeekDispatched = false;
  bool _ensurePlayAfterResume = false;
  int _resumeSeekAttempts = 0;
  Timer? _resumeSafetyTimer;
  VoidCallback? _widResyncDisposer;

  PlayerDrawerKind _activeDrawer = PlayerDrawerKind.none;
  bool _isRefreshingSourcesDrawer = false;
  bool _isScrapingMoreBatches = false;
  int _currentBatch = 1;
  int _totalBatches = 1;
  final Set<String> _failedStreamUrls = {};
  final Map<String, int> _failedHostCounts = {};
  bool _autoSwitchEnabled = true;
  bool _playedFromCache = false;
  bool _hasAutoRescrapedFromCache = false;
  Timer? _playbackWatchdogTimer;
  Timer? _bufferingWatchdogTimer;
  final ValueNotifier<String?> _failoverNotice = ValueNotifier(null);
  Timer? _failoverNoticeTimer;
  SourceOrchestrator? _drawerRefreshOrchestrator;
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
    _availableStreams.value = widget.availableStreams ?? const [];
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

  void _configureHardwareAndBuffer(Player? p, {bool useSoftwareFallback = false}) {
    try {
      final platform = p?.platform as dynamic;
      platform?.setProperty('audio-channels', 'auto-safe');
      platform?.setProperty('framedrop', 'vo');
      platform?.setProperty('video-sync', 'audio');
      platform?.setProperty('vd-lavc-threads', '4');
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
      if (useSoftwareFallback) {
        platform?.setProperty('scale', 'bilinear');
        platform?.setProperty('cscale', 'bilinear');
        platform?.setProperty('dscale', 'bilinear');
        platform?.setProperty('sws-scaler', 'fast-bilinear');
        platform?.setProperty('opengl-pbo', 'yes');
        platform?.setProperty('vd-lavc-skiploopfilter', 'nonref');
      }
    } catch (_) {}
  }

  void _initPlayerInstance() {
    _createPlayerAndController();
    _attachPlayerListeners();
    _loadInitialSubtitleSettings();
    _loadSubtitlesAsync();
    _progressSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    _startPlayback();
  }

  void _createPlayerAndController() {
    _surfaceAttachedForCurrentPlayer = false;
    final expectedEpoch = _playerEpoch;
    final useSw = _useSoftwareVideoFallback;
    final player = Player(
      configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024),
    );
    _configureHardwareAndBuffer(player, useSoftwareFallback: useSw);
    _player = player;
    final controller = VideoController(
      player,
      configuration: useSw
          ? const VideoControllerConfiguration(
              enableHardwareAcceleration: false,
              vo: 'gpu',
              hwdec: 'no',
            )
          : const VideoControllerConfiguration(
              enableHardwareAcceleration: true,
              vo: 'mediacodec_embed',
              hwdec: 'mediacodec',
            ),
    );
    _videoController = controller;
    _waitForSurfaceAttachAndSyncResume(controller, expectedEpoch);
  }

  Future<void> _waitForSurfaceAttachAndSyncResume(VideoController controller, int expectedEpoch) async {
    _widResyncDisposer?.call();
    _widResyncDisposer = null;
    try {
      final platformCtrl = await controller.platform.future;
      if (!mounted || expectedEpoch != _playerEpoch) return;
      final dynamic dyn = platformCtrl;
      final ValueNotifier<int?>? widNotifier = dyn.wid as ValueNotifier<int?>?;
      if (widNotifier != null) {
        if (widNotifier.value == null || widNotifier.value == 0) {
          final completer = Completer<void>();
          void onWid() {
            if (widNotifier.value != null && widNotifier.value != 0 && !completer.isCompleted) {
              completer.complete();
            }
          }
          widNotifier.addListener(onWid);
          await completer.future.timeout(const Duration(seconds: 10), onTimeout: () {});
          try {
            widNotifier.removeListener(onWid);
          } catch (_) {}
        }
        if (!mounted || expectedEpoch != _playerEpoch) return;
        await dyn.lock.synchronized(() async {});

        if (!mounted || expectedEpoch != _playerEpoch) return;
        int? lastWid = widNotifier.value;
        void onWidChange() async {
          if (!mounted || expectedEpoch != _playerEpoch) return;
          final nextWid = widNotifier.value;
          if (nextWid == lastWid) return;
          lastWid = nextWid;
          if (nextWid == null || nextWid == 0) {
            _surfaceAttachedForCurrentPlayer = false;
            return;
          }
          _surfaceAttachedForCurrentPlayer = false;
          try {
            await dyn.lock.synchronized(() async {});
          } catch (_) {}
          if (!mounted || expectedEpoch != _playerEpoch) return;
          _surfaceAttachedForCurrentPlayer = true;
          final dur = _player.state.duration;
          if (dur <= Duration.zero) return;
          final recoverTarget = _pendingResumePosition ??
              (_recentResumeTarget != null &&
                      _recentResumeTarget! > const Duration(seconds: 5) &&
                      _player.state.position.inSeconds < 5
                  ? _recentResumeTarget
                  : null);
          if (recoverTarget != null && !_isSwitchingStream) {
            _pendingResumePosition = recoverTarget;
            _isResumeSeekDispatched = false;
            _resumeSeekAttempts = 0;
            _checkAndTriggerResumeSeek(dur);
          } else if (_ensurePlayAfterResume && !_player.state.playing) {
            _player.play();
          }
        }
        widNotifier.addListener(onWidChange);
        _widResyncDisposer = () {
          try {
            widNotifier.removeListener(onWidChange);
          } catch (_) {}
        };
      }
    } catch (_) {}

    if (!mounted || expectedEpoch != _playerEpoch) return;
    _surfaceAttachedForCurrentPlayer = true;
    final dur = _player.state.duration;
    if (dur > Duration.zero) {
      _onMediaReady();
      if (_pendingResumePosition != null && !_isSwitchingStream) {
        _isResumeSeekDispatched = false;
        _resumeSeekAttempts = 0;
        _checkAndTriggerResumeSeek(dur);
      }
    }
  }

  Future<void> _resolveStoredResumePosition() async {
    if (_pendingResumePosition != null) return;
    if (widget.imdbId.isEmpty && (widget.tmdbId == null || widget.tmdbId! <= 0)) return;
    try {
      if (_isTv && _currentSeason != null && _currentEpisode != null) {
        final epProg = await StorageService.instance.getEpisodeProgress(
          widget.imdbId,
          season: _currentSeason!,
          episode: _currentEpisode!,
          tmdbId: widget.tmdbId,
        );
        if (mounted && epProg != null && !epProg.isCompleted && epProg.progress < 0.92 && epProg.positionMs >= 10000) {
          _pendingResumePosition = Duration(milliseconds: epProg.positionMs);
        }
      } else if (!_isTv) {
        final entry = await StorageService.instance.getContinueWatchingEntry(
          widget.imdbId,
          tmdbId: widget.tmdbId,
        );
        if (mounted && entry != null && entry.progress < 0.92 && entry.positionMs >= 10000) {
          _pendingResumePosition = Duration(milliseconds: entry.positionMs);
        }
      }
    } catch (_) {}
  }

  Future<void> _startPlayback() async {
    await _resolveStoredResumePosition();
    if (!mounted) return;
    if (_currentStreamUrl.isNotEmpty) {
      await _openCurrentStream();
    } else {
      await _resolveAndAutoPlay();
    }
  }

  Future<void> _resolveAndAutoPlay({
    int? overrideSeason,
    int? overrideEpisode,
    String? overrideTitle,
    int? overrideResumeSeconds,
    bool resetEpisodeData = false,
    bool forceRefresh = false,
    bool preserveExistingPosition = false,
  }) async {
    _orchestrator?.cancel();
    if (!mounted) return;

    if (resetEpisodeData) {
      _saveProgress();
      await _player.pause();
      await _player.stop();
      _hasAutoRescrapedFromCache = false;
    } else if (overrideResumeSeconds == null) {
      await _resolveStoredResumePosition();
      if (!mounted) return;
    }

    _playedFromCache = false;
    _failedStreamUrls.clear();
    _failedHostCounts.clear();
    _scrapeStatus.value = forceRefresh ? 'Rescraping sources...' : 'Checking cached streams...';
    _availableStreams.value = const [];
    setState(() {
      _isScrapingStreams = true;
      _errorMessage = null;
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
        _savedSubPref = null;
        _subtitlesDisabledByUser = false;
        _autoAudioSelectedForCurrentMedia = false;
        _userManuallySelectedAudio = false;
      }
    });

    if (resetEpisodeData) {
      _loadInitialSubtitleSettings();
      _loadSubtitlesAsync();
      _refreshEpisodeProgress();
    }

    try {
      if (!forceRefresh) {
        final cached = await StorageService.instance.getCachedStreams(
          widget.mediaType,
          widget.imdbId,
          tmdbId: widget.tmdbId,
          season: _currentSeason,
          episode: _currentEpisode,
        );
        if (!mounted) return;

        if (cached != null && cached.streams.isNotEmpty) {
          _scrapeStatus.value = 'Health checking ${cached.streams.length} cached streams...';
          final healthRes = await StreamRanker.checkCachedStreamsHealth(
            cached.streams,
            onProgress: (msg, _, __) {
              if (mounted) _scrapeStatus.value = msg;
            },
          );
          if (!mounted) return;

          if (healthRes.healthy.isNotEmpty) {
            _playedFromCache = true;
            _availableStreams.value = [...healthRes.healthy, ...healthRes.failed];
            setState(() {
              _totalBatches = cached.totalBatches;
              _currentBatch = cached.currentBatch;
              _isScrapingStreams = false;
            });
            await _switchStream(
              healthRes.healthy.first,
              preserveExistingPosition: preserveExistingPosition,
              resetSubtitles: false,
            );
            return;
          }

          await StorageService.instance.clearCachedStreamsForItem(
            widget.mediaType,
            widget.imdbId,
            tmdbId: widget.tmdbId,
            season: _currentSeason,
            episode: _currentEpisode,
          );
          _scrapeStatus.value = 'Cached streams failed health check. Rescraping...';
        }
      }

      final orchestrator = await SourceOrchestrator.createRemoteOrchestrator();
      _orchestrator = orchestrator;
      final summary = _mediaSummary;
      final target = MediaScrapeTarget(
        imdbId: widget.imdbId,
        title: summary.title,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        year: int.tryParse(summary.releaseDate.split('-').first),
        genres: summary.genres.map((g) => g.name).toList(),
        originalLanguage: summary.originalLanguage,
      );

      final plans = orchestrator.planBatches(target);
      final totalBatches = plans.isEmpty ? 1 : plans.length;
      final collected = <StreamSource>[];
      int usedBatch = 1;

      for (int b = 1; b <= totalBatches; b++) {
        if (!mounted) return;
        _scrapeStatus.value = 'Running batch $b of $totalBatches...';
        final res = await orchestrator.scrapeBatch(
          target: target,
          batchNumber: b,
          onProgress: (status) {
            if (mounted) _scrapeStatus.value = status;
          },
        );
        usedBatch = b;
        if (res.streams.isNotEmpty) {
          for (final s in res.streams) {
            if (!collected.any((c) => c.url == s.url)) collected.add(s);
          }
          if (res.hasQualifiedStreams) break;
        }
      }

      var streams = collected;
      if (!streams.any((s) => !s.isFailed)) {
        final backendStreams = await orchestrator.scrapeWithBackendFallback(
          target: target,
          onProgress: (status) {
            if (mounted) _scrapeStatus.value = status;
          },
        );
        if (backendStreams.isNotEmpty) {
          final seen = streams.map((s) => s.url).toSet();
          streams = [...streams, ...backendStreams.where((s) => !seen.contains(s.url))];
        }
      }

      if (!mounted) return;
      if (streams.isEmpty) {
        setState(() {
          _totalBatches = totalBatches;
          _currentBatch = usedBatch;
          _isScrapingStreams = false;
          _errorMessage = 'No active streams found for this title.';
        });
        return;
      }

      if (streams.any((s) => !s.isFailed && s.headroomRatio == null)) {
        _scrapeStatus.value = 'Ranking ${streams.length} streams by speed & quality...';
        try {
          final ranked = await StreamRanker.rankStreams(
            streams.where((s) => !s.isFailed).toList(),
            runtimeMinutes: widget.runtimeMinutes,
            onProgress: (msg, _, __) {
              if (mounted) _scrapeStatus.value = msg;
            },
          );
          final priorFailed = streams.where((s) => s.isFailed).toList();
          streams = [
            ranked.topStream,
            ...ranked.fallbackStreams,
            ...ranked.unprobedStreams,
            ...ranked.failedStreams,
            ...priorFailed,
          ];
        } catch (_) {}
      }

      if (!mounted) return;
      final firstHealthyIdx = streams.indexWhere((s) => !s.isFailed && !_failedStreamUrls.contains(s.url));
      if (firstHealthyIdx == -1) {
        _availableStreams.value = streams;
        setState(() {
          _totalBatches = totalBatches;
          _currentBatch = usedBatch;
          _isScrapingStreams = false;
          _errorMessage = 'All discovered streams failed responsiveness checks. Open Sources or Retry.';
        });
        return;
      }
      final optimal = streams[firstHealthyIdx];
      _playedFromCache = false;
      await StorageService.instance.saveCachedStreams(
        widget.mediaType,
        widget.imdbId,
        streams,
        tmdbId: widget.tmdbId,
        season: _currentSeason,
        episode: _currentEpisode,
        currentBatch: usedBatch,
        totalBatches: totalBatches,
      );
      if (!mounted) return;
      _availableStreams.value = streams;
      setState(() {
        _totalBatches = totalBatches;
        _currentBatch = usedBatch;
        _isScrapingStreams = false;
      });

      await _switchStream(
        optimal,
        preserveExistingPosition: preserveExistingPosition,
        resetSubtitles: false,
      );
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

    final activeEpoch = _playerEpoch;
    final activePlayer = _player;
    Timer? errorDebounceTimer;
    _subscriptions.add(activePlayer.stream.error.listen((error) {
      if (!mounted || activeEpoch != _playerEpoch || error.isEmpty || _isScrapingStreams || _isSwitchingStream) return;
      if (!_triedSoftwareFallbackForCurrentUrl && _isCodecOrHwdecError(error)) {
        _trySoftwareVideoFallback();
        return;
      }
      final posAtError = activePlayer.state.position;
      errorDebounceTimer?.cancel();
      errorDebounceTimer = Timer(const Duration(milliseconds: 1800), () {
        if (!mounted || activeEpoch != _playerEpoch || _isScrapingStreams || _isSwitchingStream) return;
        final stalledOrStopped = !activePlayer.state.playing ||
            (activePlayer.state.buffering && (activePlayer.state.position - posAtError).abs() <= const Duration(seconds: 1));
        if (stalledOrStopped) {
          _handlePlaybackFailure(error);
        }
      });
    }));

    _subscriptions.add(activePlayer.stream.tracks.listen((tracks) {
      if (!mounted || activeEpoch != _playerEpoch) return;
      final embedded = tracks.subtitle
          .where((t) => t.id != 'no' && t.id != 'auto')
          .map((t) => SubtitleTrackInfo(
                id: t.id,
                name: t.title?.isNotEmpty == true ? t.title! : (t.language ?? 'Embedded Track'),
                language: t.language ?? 'und',
                url: '',
              ))
          .toList();

      _embeddedSubtitles = embedded;
      _rebuildMergedSubtitles(tryAutoSelect: _selectedSubtitle == null && !_subtitlesDisabledByUser);
      if (!_isSwitchingStream && !_isResumeSeekDispatched && _pendingResumePosition == null) {
        _autoSelectPreferredAudio(tracks.audio);
      }
    }));

    _subscriptions.add(activePlayer.stream.duration.listen((dur) {
      if (!mounted || activeEpoch != _playerEpoch) return;
      if (dur > Duration.zero) {
        if (_isSwitchingStream) _isSwitchingStream = false;
        _onMediaReady();
        if (_pendingResumePosition != null && !_isResumeSeekDispatched) {
          _checkAndTriggerResumeSeek(dur);
        }
      }
    }));

    _subscriptions.add(activePlayer.stream.buffering.listen((isBuffering) {
      if (!mounted || activeEpoch != _playerEpoch) return;
      if (!isBuffering) {
        _bufferingWatchdogTimer?.cancel();
        _bufferingWatchdogTimer = null;
        if (_ensurePlayAfterResume) {
          _ensurePlayAfterResume = false;
          if (!activePlayer.state.playing) activePlayer.play();
        }
      } else if (!_isScrapingStreams && !_isSwitchingStream) {
        _startBufferingWatchdog(activePlayer, activeEpoch);
      }
    }));

    _subscriptions.add(activePlayer.stream.playing.listen((playing) {
      if (!mounted || activeEpoch != _playerEpoch) return;
      if (!playing) {
        if (!activePlayer.state.buffering && !_ensurePlayAfterResume && _pendingResumePosition == null) {
          _cancelPlaybackWatchdog();
        }
        _saveProgress();
      } else {
        if (!activePlayer.state.buffering) _ensurePlayAfterResume = false;
        if (activePlayer.state.duration > Duration.zero) {
          _onMediaReady();
        }
      }
    }));

    _subscriptions.add(activePlayer.stream.position.listen((pos) {
      if (!mounted || activeEpoch != _playerEpoch || _isSwitchingStream) return;
      if (pos > Duration.zero) {
        _playbackWatchdogTimer?.cancel();
        _playbackWatchdogTimer = null;
      }
      if (!_useSoftwareVideoFallback &&
          !_triedSoftwareFallbackForCurrentUrl &&
          pos > const Duration(seconds: 3) &&
          activePlayer.state.playing &&
          activePlayer.state.duration > Duration.zero &&
          activePlayer.state.width == null &&
          activePlayer.state.videoParams.dw == null &&
          activePlayer.state.tracks.video.any((v) => v.id != 'no' && v.id != 'auto')) {
        _trySoftwareVideoFallback();
        return;
      }
      final dur = activePlayer.state.duration;
      if (_pendingResumePosition != null && _surfaceAttachedForCurrentPlayer && dur > Duration.zero) {
        if ((pos - _pendingResumePosition!).inSeconds.abs() <= 5) {
          _finishResumeSeek(_pendingResumePosition!);
        } else if (!_isResumeSeekDispatched) {
          _checkAndTriggerResumeSeek(dur);
        }
      } else if (_recentResumeTarget != null && (pos - _recentResumeTarget!).inSeconds.abs() > 15 && pos > _recentResumeTarget!) {
        _recentResumeTarget = null;
      }
    }));
  }

  void _finishResumeSeek(Duration target) {
    _resumeSafetyTimer?.cancel();
    _recentResumeTarget = target;
    _pendingResumePosition = null;
    _isResumeSeekDispatched = false;
    _resumeSeekAttempts = 0;
    _ensurePlayAfterResume = true;
    _autoSelectPreferredAudio(_player.state.tracks.audio);
    if (!_player.state.playing) _player.play();
  }

  void _checkAndTriggerResumeSeek(Duration dur) {
    if (_pendingResumePosition == null || _isResumeSeekDispatched || _isSwitchingStream) return;
    if (!_surfaceAttachedForCurrentPlayer || dur <= Duration.zero) return;

    final target = _pendingResumePosition!;
    if (target <= Duration.zero || target >= dur) {
      _pendingResumePosition = null;
      _recentResumeTarget = null;
      _isResumeSeekDispatched = false;
      _resumeSeekAttempts = 0;
      return;
    }

    if ((_player.state.position - target).inSeconds.abs() <= 5) {
      _finishResumeSeek(target);
      return;
    }

    if (_resumeSeekAttempts >= 6) {
      _pendingResumePosition = null;
      _isResumeSeekDispatched = false;
      _resumeSeekAttempts = 0;
      return;
    }

    _isResumeSeekDispatched = true;
    _ensurePlayAfterResume = true;
    _resumeSeekAttempts++;
    final expectedEpoch = _playerEpoch;
    _player.seek(target).then((_) {
      if (!mounted || expectedEpoch != _playerEpoch) return;
      if (!_player.state.playing) _player.play();
    }).catchError((_) {});

    _resumeSafetyTimer?.cancel();
    _resumeSafetyTimer = Timer(const Duration(milliseconds: 2800), () {
      if (!mounted || expectedEpoch != _playerEpoch || _pendingResumePosition == null) return;
      if ((_player.state.position - target).inSeconds.abs() <= 5) {
        _finishResumeSeek(target);
        return;
      }
      _isResumeSeekDispatched = false;
      final currentDur = _player.state.duration;
      if (_resumeSeekAttempts >= 6) {
        _pendingResumePosition = null;
        _resumeSeekAttempts = 0;
      } else if (currentDur > Duration.zero) {
        _checkAndTriggerResumeSeek(currentDur);
      }
    });
  }

  void _startPlaybackWatchdog() {
    _playbackWatchdogTimer?.cancel();
    final expectedEpoch = _playerEpoch;
    _playbackWatchdogTimer = Timer(const Duration(seconds: 10), () {
      if (mounted &&
          expectedEpoch == _playerEpoch &&
          !_isScrapingStreams &&
          !_isSwitchingStream &&
          _player.state.position == Duration.zero &&
          _player.state.duration == Duration.zero) {
        _handlePlaybackFailure('Stream stalled: failed to load within 10 seconds');
      }
    });
  }

  void _startBufferingWatchdog(Player activePlayer, int expectedEpoch) {
    _bufferingWatchdogTimer?.cancel();
    final posAtStart = activePlayer.state.position;
    final waitDuration = _pendingResumePosition != null ? const Duration(seconds: 14) : const Duration(seconds: 12);
    _bufferingWatchdogTimer = Timer(waitDuration, () {
      if (!mounted || expectedEpoch != _playerEpoch || _isScrapingStreams || _isSwitchingStream) return;
      if (!activePlayer.state.buffering) return;
      if (!activePlayer.state.playing && !_ensurePlayAfterResume && _pendingResumePosition == null) return;
      if ((activePlayer.state.position - posAtStart).abs() <= const Duration(seconds: 1)) {
        _handlePlaybackFailure('Stream stalled: buffering timed out');
      } else {
        _startBufferingWatchdog(activePlayer, expectedEpoch);
      }
    });
  }

  void _cancelPlaybackWatchdog() {
    _playbackWatchdogTimer?.cancel();
    _playbackWatchdogTimer = null;
    _bufferingWatchdogTimer?.cancel();
    _bufferingWatchdogTimer = null;
  }

  void _showFailoverNotice(String message) {
    if (!mounted) return;
    _failoverNoticeTimer?.cancel();
    _failoverNotice.value = message;
    _failoverNoticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) _failoverNotice.value = null;
    });
  }

  String _classifyPlaybackError(String err) {
    final low = err.toLowerCase();
    for (final code in const ['401', '403', '404', '410', '429', '500', '502', '503', '504']) {
      if (err.contains(code)) return 'HTTP $code';
    }
    if (low.contains('html challenge')) return 'HTML Challenge';
    if (low.contains('invalid playlist') || low.contains('empty playlist')) return 'Invalid Playlist';
    if (low.contains('recognize file format') || low.contains('invalid data') || low.contains('demuxer')) {
      return 'Invalid Media';
    }
    if (low.contains('ssl') || low.contains('handshake') || low.contains('certificate')) return 'SSL Error';
    if (low.contains('codec') || low.contains('decode')) return 'Decode Error';
    if (low.contains('timeout') || low.contains('timed out') || low.contains('stalled')) return 'Timed Out';
    if (low.contains('network') || low.contains('connection') || low.contains('socket') || low.contains('failed to open')) {
      return 'Network Error';
    }
    return 'Failed';
  }

  bool _isHostLevelFailure(String badge) => const {
        'Timed Out',
        'Network Error',
        'SSL Error',
        'HTTP 429',
        'HTTP 502',
        'HTTP 503',
        'HTTP 504',
      }.contains(badge);

  bool _isCodecOrHwdecError(String err) {
    final low = err.toLowerCase();
    return low.contains('codec') ||
        low.contains('hwdec') ||
        low.contains('mediacodec') ||
        low.contains('decoder') ||
        low.contains('could not open');
  }

  Future<bool> _trySoftwareVideoFallback() async {
    if (_triedSoftwareFallbackForCurrentUrl || _currentStreamUrl.isEmpty || _isSwitchingStream) {
      return false;
    }
    _triedSoftwareFallbackForCurrentUrl = true;
    _useSoftwareVideoFallback = true;
    final currentSource = _availableStreams.value.cast<StreamSource?>().firstWhere(
          (s) => s != null && s.url == _currentStreamUrl,
          orElse: () => null,
        ) ??
        StreamSource(
          url: _currentStreamUrl,
          quality: _currentQuality,
          provider: _currentProvider,
          headers: _currentHeaders,
          subtitles: _currentStreamSubtitles,
        );
    _failedStreamUrls.remove(_currentStreamUrl);
    await _switchStream(
      currentSource,
      preserveExistingPosition: true,
      resetSubtitles: false,
      preserveDecodeMode: true,
    );
    return true;
  }

  Future<void> _handlePlaybackFailure(String err) async {
    if (!mounted || _isSwitchingStream || _currentStreamUrl.isEmpty) return;
    if (!_triedSoftwareFallbackForCurrentUrl && _isCodecOrHwdecError(err)) {
      if (await _trySoftwareVideoFallback()) return;
    }
    _cancelPlaybackWatchdog();
    _failedStreamUrls.add(_currentStreamUrl);

    final badge = _classifyPlaybackError(err);
    final failedHost = Uri.tryParse(_currentStreamUrl)?.host.toLowerCase() ?? '';
    bool quarantineHost = false;
    if (failedHost.isNotEmpty && _isHostLevelFailure(badge)) {
      final count = (_failedHostCounts[failedHost] ?? 0) + 1;
      _failedHostCounts[failedHost] = count;
      quarantineHost = count >= 2 || badge == 'SSL Error';
    }

    final updated = List<StreamSource>.from(_availableStreams.value);
    for (var i = 0; i < updated.length; i++) {
      final s = updated[i];
      if (s.url == _currentStreamUrl) {
        updated[i] = s.copyWith(isFailed: true, failureReason: badge);
      } else if (quarantineHost && !s.isFailed && Uri.tryParse(s.url)?.host.toLowerCase() == failedHost) {
        _failedStreamUrls.add(s.url);
        updated[i] = s.copyWith(isFailed: true, failureReason: 'Host Unresponsive');
      }
    }
    final active = updated.where((s) => !s.isFailed && !_failedStreamUrls.contains(s.url)).toList();
    final failed = updated.where((s) => s.isFailed || _failedStreamUrls.contains(s.url)).toList();
    _availableStreams.value = [...active, ...failed];

    if (!_autoSwitchEnabled) {
      if (mounted) setState(() => _errorMessage = 'Playback failed ($badge). Auto-fallback is disabled.');
      return;
    }

    StreamSource? fallback;
    for (final s in _availableStreams.value) {
      if (_failedStreamUrls.contains(s.url) || s.isFailed || s.url == _currentStreamUrl) continue;
      final h = Uri.tryParse(s.url)?.host.toLowerCase() ?? '';
      if (!_failedHostCounts.containsKey(h)) {
        fallback = s;
        break;
      }
    }
    fallback ??= _availableStreams.value.cast<StreamSource?>().firstWhere(
          (s) => s != null && !_failedStreamUrls.contains(s.url) && !s.isFailed && s.url != _currentStreamUrl,
          orElse: () => null,
        );

    if (fallback == null) {
      if (_playedFromCache && !_hasAutoRescrapedFromCache) {
        _hasAutoRescrapedFromCache = true;
        final resumeSec = (!_isResumeSeekDispatched && _pendingResumePosition != null)
            ? _pendingResumePosition!.inSeconds
            : _player.state.position.inSeconds;
        await StorageService.instance.clearCachedStreamsForItem(
          widget.mediaType,
          widget.imdbId,
          tmdbId: widget.tmdbId,
          season: _currentSeason,
          episode: _currentEpisode,
        );
        if (!mounted) return;
        _showFailoverNotice('Cached streams failed. Rescraping sources…');
        await _resolveAndAutoPlay(
          forceRefresh: true,
          overrideResumeSeconds: resumeSec > 0 ? resumeSec : null,
          preserveExistingPosition: resumeSec > 0,
        );
        return;
      }
      if (mounted) {
        setState(() => _errorMessage = 'Playback failed ($badge). No working streams left.');
      }
      return;
    }

    final label = [if (fallback.provider.isNotEmpty) fallback.provider, if (fallback.quality.isNotEmpty) fallback.quality].join(' · ');
    _showFailoverNotice('Switching to $label…');
    await _switchStream(fallback, preserveExistingPosition: true, resetSubtitles: false);
    _probeUnprobedAvailableStreams();
  }

  void _probeUnprobedAvailableStreams() {
    final unprobed = _availableStreams.value
        .where((s) => s.headroomRatio == null && !s.isFailed && !_failedStreamUrls.contains(s.url))
        .toList();
    if (unprobed.isEmpty) return;

    Future.microtask(() async {
      for (final stream in unprobed) {
        if (!mounted || _failedStreamUrls.contains(stream.url)) continue;
        final runtimeMins = _player.state.duration > Duration.zero
            ? _player.state.duration.inMinutes
            : widget.runtimeMinutes;
        final metrics = await StreamRanker.probeStream(
          stream,
          runtimeMinutes: runtimeMins,
          timeout: const Duration(milliseconds: 2500),
        );
        if (!mounted) break;

        final updated = List<StreamSource>.from(_availableStreams.value);
        final idx = updated.indexWhere((s) => s.url == stream.url);
        if (idx == -1) continue;

        if (metrics == null || metrics.explicitError != null || metrics.headroomRatio <= 0.0) {
          _failedStreamUrls.add(stream.url);
          updated[idx] = stream.copyWith(isFailed: true, failureReason: metrics?.explicitError ?? 'Stalled');
        } else {
          updated[idx] = stream.copyWith(headroomRatio: metrics.headroomRatio);
        }

        final active = updated.where((s) => !s.isFailed && !_failedStreamUrls.contains(s.url)).toList()
          ..sort(StreamRanker.compareBySpeed);
        final failed = updated.where((s) => s.isFailed || _failedStreamUrls.contains(s.url)).toList();
        if (mounted) _availableStreams.value = [...active, ...failed];
      }
    });
  }

  Future<void> _openCurrentStream() async {
    if (_currentStreamUrl.isEmpty) return;
    _isMediaLoaded = false;
    try {
      _startPlaybackWatchdog();
      await _player.open(
        Media(_currentStreamUrl, httpHeaders: _requestHeaders),
        play: true,
      );
    } catch (e) {
      if (mounted) await _handlePlaybackFailure(e.toString());
    }
  }

  Future<void> _switchStream(
    StreamSource newStream, {
    bool preserveExistingPosition = true,
    bool resetSubtitles = true,
    bool preserveDecodeMode = false,
  }) async {
    if (_isSwitchingStream) return;
    _isSwitchingStream = true;

    final pos = preserveExistingPosition ? _player.state.position : Duration.zero;
    final resumeTarget = pos > const Duration(seconds: 5) ? pos : _pendingResumePosition;
    if (preserveExistingPosition && pos > const Duration(seconds: 5)) _saveProgress();

    final oldPlayer = _player;
    _playerEpoch++;

    Object? openError;
    try {
      _cancelPlaybackWatchdog();
      _resumeSafetyTimer?.cancel();
      _widResyncDisposer?.call();
      _widResyncDisposer = null;
      for (final s in _subscriptions) {
        s.cancel();
      }
      _subscriptions.clear();

      if (!mounted) {
        _isSwitchingStream = false;
        return;
      }

      if (!preserveDecodeMode) {
        _useSoftwareVideoFallback = false;
        _triedSoftwareFallbackForCurrentUrl = false;
      }

      _createPlayerAndController();

      setState(() {
        _currentStreamUrl = newStream.url;
        _currentQuality = newStream.quality;
        _currentProvider = newStream.provider;
        _currentHeaders = newStream.headers;
        _currentStreamSubtitles = newStream.subtitles;
        _embeddedSubtitles = [];
        if (resetSubtitles || (_savedSubPref?.track == null && _savedSubPref?.isOff != true)) {
          _selectedSubtitle = null;
          _subtitlesDisabledByUser = _savedSubPref?.isOff == true;
        }
        _autoAudioSelectedForCurrentMedia = false;
        _userManuallySelectedAudio = false;
        _pendingResumePosition = resumeTarget;
        _recentResumeTarget = null;
        _isResumeSeekDispatched = false;
        _ensurePlayAfterResume = false;
        _resumeSeekAttempts = 0;
        _isMediaLoaded = false;
        _isScrapingStreams = false;
        _errorMessage = null;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        oldPlayer.stop().catchError((_) {}).whenComplete(() {
          oldPlayer.dispose().catchError((_) {});
        });
      });

      _attachPlayerListeners();
      _rebuildMergedSubtitles(tryAutoSelect: true);
      _startPlaybackWatchdog();

      await _player.open(
        Media(newStream.url, httpHeaders: _requestHeaders),
        play: true,
      );
    } catch (e) {
      openError = e;
    } finally {
      _isSwitchingStream = false;
    }
    if (openError != null && mounted) {
      await _handlePlaybackFailure(openError.toString());
    }
  }

  Future<void> _loadInitialSubtitleSettings() async {
    final prefAudio = await AppSettingsService.instance.getPreferredAudioLanguage();
    final prefLang = await AppSettingsService.instance.getPreferredSubtitleLanguage();
    final savedFontSize = await StorageService.instance.getSubtitleFontSize(defaultSize: 22.0);
    final savedPref = await StorageService.instance.getSavedSubtitlePreference(
      widget.imdbId,
      tmdbId: widget.tmdbId,
      mediaType: widget.mediaType,
      season: _currentSeason,
      episode: _currentEpisode,
    );
    if (!mounted) return;
    setState(() {
      _preferredAudioLang = prefAudio;
      _preferredSubLang = prefLang;
      _subtitleFontSize = savedFontSize.clamp(14.0, 48.0);
      _savedSubPref = savedPref;
      _subtitleDelaySeconds = savedPref.delaySeconds;
      if (savedPref.isOff) {
        _subtitlesDisabledByUser = true;
        _selectedSubtitle = null;
      }
    });
    _applySubtitleDelayProperty();
    _rebuildMergedSubtitles(tryAutoSelect: !_subtitlesDisabledByUser && _selectedSubtitle == null);
    _autoSelectPreferredAudio(_player.state.tracks.audio);
  }

  void _autoSelectPreferredAudio(List<AudioTrack> tracks) {
    if (_autoAudioSelectedForCurrentMedia || _userManuallySelectedAudio || tracks.isEmpty) return;
    final pref = _preferredAudioLang.trim();
    if (pref.isEmpty) return;

    for (final track in tracks) {
      if (track.id == 'no' || track.id == 'auto') continue;
      if (StreamPriorityCalculator.matchesAudioLanguage(
        pref,
        trackLanguage: track.language,
        trackTitle: track.title,
      )) {
        _autoAudioSelectedForCurrentMedia = true;
        if (_player.state.track.audio.id != track.id) {
          _player.setAudioTrack(track);
        }
        break;
      }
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
    final savedTrack = _savedSubPref?.track;
    final backendList = savedTrack != null &&
            savedTrack.url.isNotEmpty &&
            !_backendSubtitles.any((t) => t.url == savedTrack.url)
        ? [savedTrack, ..._backendSubtitles]
        : _backendSubtitles;

    final merged = SubtitleTrackInfo.mergeAndPrioritize(
      streamSubtitles: _currentStreamSubtitles,
      embeddedSubtitles: _embeddedSubtitles,
      backendSubtitles: backendList,
      preferredLanguage: _preferredSubLang,
    );

    SubtitleTrackInfo? autoTrack;
    if (tryAutoSelect) {
      if (_savedSubPref?.isOff == true) {
        _subtitlesDisabledByUser = true;
      } else if (savedTrack != null && savedTrack.url.isNotEmpty) {
        for (final track in merged) {
          if (track.url == savedTrack.url) {
            autoTrack = track;
            break;
          }
        }
      } else if (_preferredSubLang.trim().toLowerCase() != 'off') {
        for (final track in merged) {
          if (track.matchesLanguage(_preferredSubLang)) {
            autoTrack = track;
            break;
          }
        }
      }
    }

    setState(() => _subtitles = merged);
    if (autoTrack != null) _applySubtitleTrack(autoTrack, persistSelection: false);
  }

  void _applySubtitleDelayProperty() {
    try {
      final platform = _player.platform as dynamic;
      platform?.setProperty('sub-delay', _subtitleDelaySeconds.toStringAsFixed(3));
    } catch (_) {}
  }

  void _onMediaReady() {
    if (_isMediaLoaded || _currentStreamUrl.isEmpty || _isScrapingStreams) return;
    _isMediaLoaded = true;
    _applySubtitleDelayProperty();
    _autoSelectPreferredAudio(_player.state.tracks.audio);
    if (_subtitlesDisabledByUser) {
      _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    if (_selectedSubtitle != null) {
      _applySubtitleTrack(_selectedSubtitle!, persistSelection: false);
    } else {
      _rebuildMergedSubtitles(tryAutoSelect: true);
    }
  }

  Future<void> _applySubtitleTrack(SubtitleTrackInfo track, {bool persistSelection = true}) async {
    setState(() {
      _selectedSubtitle = track;
      _subtitlesDisabledByUser = false;
    });

    if (persistSelection) {
      final shouldPersistTrack = track.isExternal && !track.isFromStream;
      _savedSubPref = SavedSubtitlePreference(
        track: shouldPersistTrack ? track : null,
        isOff: false,
        delaySeconds: _subtitleDelaySeconds,
      );
      await StorageService.instance.setSavedSubtitleSelection(
        widget.imdbId,
        tmdbId: widget.tmdbId,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        track: shouldPersistTrack ? track : null,
        isOff: false,
      );
    }

    if (!_isMediaLoaded || _currentStreamUrl.isEmpty) return;
    if (track.isExternal && track.url.isNotEmpty) {
      await _player.setSubtitleTrack(SubtitleTrack.uri(track.url, title: track.name, language: track.language));
    } else if (track.id != null) {
      await _player.setSubtitleTrack(SubtitleTrack(track.id!, track.name, track.language));
    }
  }

  Future<void> _disableSubtitles({bool persistSelection = true}) async {
    setState(() {
      _selectedSubtitle = null;
      _subtitlesDisabledByUser = true;
    });
    if (persistSelection) {
      _savedSubPref = SavedSubtitlePreference(
        track: null,
        isOff: true,
        delaySeconds: _subtitleDelaySeconds,
      );
      await StorageService.instance.setSavedSubtitleSelection(
        widget.imdbId,
        tmdbId: widget.tmdbId,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        track: null,
        isOff: true,
      );
    }
    await _player.setSubtitleTrack(SubtitleTrack.no());
  }

  void _saveProgress() {
    if (_isScrapingStreams ||
        _isSwitchingStream ||
        _pendingResumePosition != null ||
        _isResumeSeekDispatched ||
        _currentStreamUrl.isEmpty) {
      return;
    }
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
    setState(() => _activeDrawer = PlayerDrawerKind.none);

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

  void _openDrawer(PlayerDrawerKind kind) {
    setState(() => _activeDrawer = kind);
    if (kind == PlayerDrawerKind.episodes) {
      _refreshEpisodeProgress();
      if (_drawerSeason == null) _loadDrawerSeason(_drawerSeasonNum);
    } else if (kind == PlayerDrawerKind.sources &&
        _availableStreams.value.isEmpty &&
        !_isScrapingStreams &&
        !_isRefreshingSourcesDrawer) {
      _refreshSourcesInDrawer();
    }
  }

  Future<void> _refreshSourcesInDrawer() async {
    if (_isRefreshingSourcesDrawer || _isScrapingMoreBatches) return;
    _drawerRefreshOrchestrator?.cancel();
    _scrapeStatus.value = 'Connecting to scrapers...';
    setState(() => _isRefreshingSourcesDrawer = true);

    try {
      final orchestrator = await SourceOrchestrator.createRemoteOrchestrator();
      _drawerRefreshOrchestrator = orchestrator;
      final summary = _mediaSummary;
      final target = MediaScrapeTarget(
        imdbId: widget.imdbId,
        title: summary.title,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        year: int.tryParse(summary.releaseDate.split('-').first),
        genres: summary.genres.map((g) => g.name).toList(),
        originalLanguage: summary.originalLanguage,
      );

      final plans = orchestrator.planBatches(target);
      final totalBatches = plans.isEmpty ? 1 : plans.length;
      final batchRes = await orchestrator.scrapeBatch(
        target: target,
        batchNumber: 1,
        onProgress: (status) {
          if (mounted) _scrapeStatus.value = status;
        },
      );
      var streams = batchRes.streams;
      if (streams.isEmpty) {
        streams = await orchestrator.scrapeWithBackendFallback(
          target: target,
          onProgress: (status) {
            if (mounted) _scrapeStatus.value = status;
          },
        );
      }

      if (!mounted) return;
      if (streams.isNotEmpty && streams.every((s) => s.headroomRatio == null)) {
        _scrapeStatus.value = 'Ranking ${streams.length} streams by speed & quality...';
        try {
          final ranked = await StreamRanker.rankStreams(
            streams,
            runtimeMinutes: widget.runtimeMinutes,
            onProgress: (msg, _, __) {
              if (mounted) _scrapeStatus.value = msg;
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
      if (streams.isNotEmpty) {
        _playedFromCache = false;
        _hasAutoRescrapedFromCache = false;
        await StorageService.instance.saveCachedStreams(
          widget.mediaType,
          widget.imdbId,
          streams,
          tmdbId: widget.tmdbId,
          season: _currentSeason,
          episode: _currentEpisode,
          currentBatch: 1,
          totalBatches: totalBatches,
        );
        if (!mounted) return;
        _availableStreams.value = streams;
      }
      setState(() {
        _totalBatches = totalBatches;
        _currentBatch = 1;
        _isRefreshingSourcesDrawer = false;
      });
    } catch (e) {
      if (mounted) {
        _scrapeStatus.value = 'Refresh failed: $e';
        setState(() => _isRefreshingSourcesDrawer = false);
      }
    }
  }

  Future<void> _scrapeNextBatchInDrawer() async {
    if (_isScrapingMoreBatches || _isRefreshingSourcesDrawer || _currentBatch >= _totalBatches) return;
    final nextBatch = _currentBatch + 1;
    _drawerRefreshOrchestrator?.cancel();
    _scrapeStatus.value = 'Scraping batch $nextBatch of $_totalBatches...';
    setState(() => _isScrapingMoreBatches = true);

    try {
      final orchestrator = await SourceOrchestrator.createRemoteOrchestrator();
      _drawerRefreshOrchestrator = orchestrator;
      final summary = _mediaSummary;
      final target = MediaScrapeTarget(
        imdbId: widget.imdbId,
        title: summary.title,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        year: int.tryParse(summary.releaseDate.split('-').first),
        genres: summary.genres.map((g) => g.name).toList(),
        originalLanguage: summary.originalLanguage,
      );

      final res = await orchestrator.scrapeBatch(
        target: target,
        batchNumber: nextBatch,
        onProgress: (status) {
          if (mounted) _scrapeStatus.value = status;
        },
      );

      if (!mounted) return;
      final existingStreams = _availableStreams.value;
      final existingUrls = existingStreams.map((s) => s.url).toSet();
      final combined = [
        ...existingStreams,
        ...res.streams.where((s) => !existingUrls.contains(s.url)),
      ];
      final active = combined.where((s) => !s.isFailed).toList()..sort(StreamRanker.compareBySpeed);
      final failed = combined.where((s) => s.isFailed).toList();

      if (active.isNotEmpty) {
        await StorageService.instance.saveCachedStreams(
          widget.mediaType,
          widget.imdbId,
          active,
          tmdbId: widget.tmdbId,
          season: _currentSeason,
          episode: _currentEpisode,
          currentBatch: nextBatch,
          totalBatches: _totalBatches,
        );
        if (!mounted) return;
      }

      _availableStreams.value = [...active, ...failed];
      setState(() {
        _currentBatch = nextBatch;
        _isScrapingMoreBatches = false;
      });
    } catch (e) {
      if (mounted) {
        _scrapeStatus.value = 'Batch $nextBatch failed: $e';
        setState(() => _isScrapingMoreBatches = false);
      }
    }
  }

  Future<void> _updateSubtitleFontSize(double size) async {
    final clamped = size.clamp(14.0, 48.0);
    setState(() => _subtitleFontSize = clamped);
    await StorageService.instance.setSubtitleFontSize(clamped);
  }

  Future<void> _updateSubtitleDelay(double delay) async {
    setState(() => _subtitleDelaySeconds = delay);
    _savedSubPref = SavedSubtitlePreference(
      track: _savedSubPref?.track,
      isOff: _savedSubPref?.isOff ?? false,
      delaySeconds: delay,
    );
    await StorageService.instance.setSubtitleDelay(
      widget.imdbId,
      delay,
      tmdbId: widget.tmdbId,
      mediaType: widget.mediaType,
      season: _currentSeason,
      episode: _currentEpisode,
    );
    _applySubtitleDelayProperty();
  }

  void _openSubtitleSheet() => _openDrawer(PlayerDrawerKind.subtitles);
  void _openAudioTrackPicker() => _openDrawer(PlayerDrawerKind.audio);
  void _openSourcePicker() => _openDrawer(PlayerDrawerKind.sources);

  @override
  void dispose() {
    _orchestrator?.cancel();
    _drawerRefreshOrchestrator?.cancel();
    _playbackWatchdogTimer?.cancel();
    _bufferingWatchdogTimer?.cancel();
    _failoverNoticeTimer?.cancel();
    _resumeSafetyTimer?.cancel();
    _widResyncDisposer?.call();
    _widResyncDisposer = null;
    _saveProgress();
    _progressSaveTimer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _player.dispose();
    _scrapeStatus.dispose();
    _availableStreams.dispose();
    _failoverNotice.dispose();

    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    applyAppPreferredOrientations();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topBar = _buildTopBar(_nextReleasedEpisode);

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
              topButtonBar: topBar,
            ),
            fullscreen: MaterialVideoControlsThemeData(
              volumeGesture: true,
              brightnessGesture: true,
              seekGesture: true,
              seekOnDoubleTap: true,
              topButtonBar: topBar,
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
                key: ValueKey(_videoController),
                controller: _videoController,
                controls: MaterialVideoControls,
                fit: _fitMode,
                subtitleViewConfiguration: SubtitleViewConfiguration(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
                  style: TextStyle(
                    fontFamily: MobileTheme.fontFamily,
                    height: 1.35,
                    fontSize: _subtitleFontSize,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    shadows: const [
                      Shadow(offset: Offset(-1.2, -1.2), blurRadius: 2, color: Colors.black),
                      Shadow(offset: Offset(1.2, -1.2), blurRadius: 2, color: Colors.black),
                      Shadow(offset: Offset(1.2, 1.2), blurRadius: 2, color: Colors.black),
                      Shadow(offset: Offset(-1.2, 1.2), blurRadius: 2, color: Colors.black),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_isScrapingStreams) _buildScrapingOverlay(),
          ValueListenableBuilder<String?>(
            valueListenable: _failoverNotice,
            builder: (_, notice, __) {
              if (notice == null || _isScrapingStreams) return const SizedBox.shrink();
              return Positioned(
                top: 56,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: MobileTheme.rail.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: MobileTheme.accent.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.sync_rounded, color: MobileTheme.accent, size: 15),
                        const SizedBox(width: 7),
                        Text(
                          notice,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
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
                          onPressed: () => _resolveAndAutoPlay(forceRefresh: true),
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
          if (_activeDrawer != PlayerDrawerKind.none) _buildActiveDrawer(),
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
            Image.network(
              backdropUrl,
              fit: BoxFit.cover,
              cacheWidth: 640,
              color: Colors.black.withValues(alpha: 0.75),
              colorBlendMode: BlendMode.darken,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          Container(color: Colors.black.withValues(alpha: 0.45)),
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
                  ValueListenableBuilder<String>(
                    valueListenable: _scrapeStatus,
                    builder: (_, status, __) => Text(
                      status,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12.5),
                    ),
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
          onPressed: () => _openDrawer(PlayerDrawerKind.episodes),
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

  Widget _buildActiveDrawer() {
    final String title;
    final Widget content;
    Widget? headerTrailing;

    switch (_activeDrawer) {
      case PlayerDrawerKind.episodes:
        title = 'Episodes';
        content = EpisodesDrawerContent(
          seasons: _seasons,
          selectedSeasonNum: _drawerSeasonNum,
          seasonData: _drawerSeason,
          isLoading: _loadingDrawerSeason,
          currentSeason: _currentSeason,
          currentEpisode: _currentEpisode,
          episodeProgress: _episodeProgress,
          onSeasonChanged: _loadDrawerSeason,
          onSelectEpisode: (ep) => _selectEpisode(_drawerSeasonNum, ep),
        );
      case PlayerDrawerKind.sources:
        title = 'Sources';
        final busy = _isScrapingStreams || _isRefreshingSourcesDrawer || _isScrapingMoreBatches;
        headerTrailing = IconButton(
          icon: Icon(
            Icons.refresh_rounded,
            size: 19,
            color: busy ? MobileTheme.textMuted : MobileTheme.textBody,
          ),
          tooltip: 'Force Rescrape',
          onPressed: busy ? null : _refreshSourcesInDrawer,
        );
        content = ListenableBuilder(
          listenable: Listenable.merge([_availableStreams, _scrapeStatus]),
          builder: (_, __) => SourcesDrawerContent(
            streams: _availableStreams.value,
            currentStreamUrl: _currentStreamUrl,
            failedStreamUrls: _failedStreamUrls,
            autoSwitchEnabled: _autoSwitchEnabled,
            onAutoSwitchChanged: (val) => setState(() => _autoSwitchEnabled = val),
            isRefreshing: _isScrapingStreams || _isRefreshingSourcesDrawer,
            isScrapingMore: _isScrapingMoreBatches,
            currentBatch: _currentBatch,
            totalBatches: _totalBatches,
            statusMessage: _scrapeStatus.value,
            onRefresh: _refreshSourcesInDrawer,
            onScrapeMore: _scrapeNextBatchInDrawer,
            onSelectStream: (s) {
              setState(() {
                _activeDrawer = PlayerDrawerKind.none;
                _failedStreamUrls.remove(s.url);
              });
              _switchStream(s);
            },
          ),
        );
      case PlayerDrawerKind.subtitles:
        title = 'Subtitles & Timing';
        content = SubtitlesDrawerContent(
          subtitles: _subtitles,
          selectedSubtitle: _selectedSubtitle,
          isLoading: _isLoadingSubtitles,
          fontSize: _subtitleFontSize,
          delaySeconds: _subtitleDelaySeconds,
          onDisableSubtitles: _disableSubtitles,
          onSelectSubtitle: _applySubtitleTrack,
          onFontSizeChanged: _updateSubtitleFontSize,
          onDelayChanged: _updateSubtitleDelay,
        );
      case PlayerDrawerKind.audio:
        title = 'Audio Tracks';
        content = AudioDrawerContent(
          tracks: _player.state.tracks.audio,
          selectedTrackId: _player.state.track.audio.id,
          onSelectTrack: (t) {
            _userManuallySelectedAudio = true;
            _player.setAudioTrack(t);
            setState(() => _activeDrawer = PlayerDrawerKind.none);
          },
        );
      case PlayerDrawerKind.none:
        return const SizedBox.shrink();
    }

    return PlayerDrawerShell(
      title: title,
      headerTrailing: headerTrailing,
      onClose: () => setState(() => _activeDrawer = PlayerDrawerKind.none),
      child: content,
    );
  }
}
