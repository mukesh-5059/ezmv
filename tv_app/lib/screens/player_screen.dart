import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_core/shared_core.dart' hide SubtitleTrack;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../theme.dart';
import '../widgets/player_dialogs.dart';
import '../widgets/player_hud.dart';
import '../widgets/stream_selector.dart';
import '../widgets/subtitle_picker_dialog.dart';
import '../widgets/tv_focus_button.dart';
import '../widgets/tv_shortcuts.dart';

String _formatDuration(int totalSeconds) {
  if (totalSeconds <= 0) return '0:00';
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  final String secStr = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final String minStr = minutes.toString().padLeft(2, '0');
    return '$hours:$minStr:$secStr';
  }
  return '$minutes:$secStr';
}

class PlayerScreen extends StatefulWidget {
  static bool isEmulator = false;

  static Future<void> detectEmulator() async {
    try {
      const channel = MethodChannel('com.alexmercerind/media_kit_video');
      isEmulator = await channel.invokeMethod<bool>('Utils.IsEmulator') ?? false;
    } catch (_) {
      isEmulator = false;
    }
  }

  final String streamUrl;
  final Map<String, String>? headers;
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
  final List<SubtitleTrackInfo>? initialSubtitles;
  final List<SeasonSummary>? seasons;
  final String? overview;
  final String? releaseDate;
  final double? ratingScore;
  final int? voteCount;
  final List<String>? genres;
  final String? originalLanguage;
  final String? seriesStatus;
  final bool isOngoing;

  const PlayerScreen({
    super.key,
    required this.streamUrl,
    this.headers,
    required this.movieTitle,
    required this.imdbId,
    this.tmdbId,
    this.mediaType = 'movie',
    this.season,
    this.episode,
    this.provider = 'Direct',
    this.quality = 'HD',
    this.initialPositionSeconds = 0,
    this.posterPath,
    this.backdropPath,
    this.availableStreams,
    this.initialSubtitles,
    this.seasons,
    this.overview,
    this.releaseDate,
    this.ratingScore,
    this.voteCount,
    this.genres,
    this.originalLanguage,
    this.seriesStatus,
    this.isOngoing = false,
  });

  factory PlayerScreen.fromMap(Map<String, dynamic> map) {
    return PlayerScreen(
      streamUrl: map['streamUrl'] as String? ?? '',
      headers: (map['headers'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())),
      movieTitle: map['movieTitle'] as String? ?? '',
      imdbId: map['imdbId'] as String? ?? '',
      tmdbId: (map['tmdbId'] as num?)?.toInt(),
      mediaType: map['mediaType'] as String? ?? 'movie',
      season: (map['season'] as num?)?.toInt(),
      episode: (map['episode'] as num?)?.toInt(),
      provider: map['provider'] as String? ?? 'Direct',
      quality: map['quality'] as String? ?? 'HD',
      initialPositionSeconds: (map['initialPositionSeconds'] as num?)?.toInt() ?? 0,
      posterPath: map['posterPath'] as String?,
      backdropPath: map['backdropPath'] as String?,
      availableStreams: (map['availableStreams'] as List?)
          ?.map((s) => s is StreamSource ? s : StreamSource.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList(),
      initialSubtitles: (map['initialSubtitles'] as List?)
          ?.map((s) => s is SubtitleTrackInfo ? s : SubtitleTrackInfo.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList(),
      seasons: (map['seasons'] as List?)?.map((s) => s is SeasonSummary ? s : SeasonSummary.fromJson(s as Map<String, dynamic>)).toList(),
      overview: map['overview'] as String?,
      releaseDate: map['releaseDate'] as String?,
      ratingScore: (map['ratingScore'] as num?)?.toDouble(),
      voteCount: (map['voteCount'] as num?)?.toInt(),
      genres: (map['genres'] as List?)?.map((g) => g.toString()).toList(),
      originalLanguage: map['originalLanguage'] as String?,
      seriesStatus: map['seriesStatus'] as String?,
      isOngoing: map['isOngoing'] as bool? ?? false,
    );
  }

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late Player _player;
  late VideoController _videoController;

  final FocusNode _mainFocusNode = FocusNode();
  final PlayerHudController _hudController = PlayerHudController();

  // Position notifiers to prevent setState churn on PlayerScreen
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _durationNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _bufferNotifier = ValueNotifier(Duration.zero);

  // OSD Focus Nodes
  final FocusNode _backButtonFocus = FocusNode(canRequestFocus: false);
  final FocusNode _playPauseButtonFocus = FocusNode();
  final FocusNode _subtitlesButtonFocus = FocusNode();
  final FocusNode _audioTrackButtonFocus = FocusNode();
  final FocusNode _sourceSwitcherButtonFocus = FocusNode();
  final FocusNode _episodesButtonFocus = FocusNode();

  Timer? _progressSaveTimer;
  Timer? _osdHideTimer;
  Timer? _seekCommitTimer;
  Timer? _playbackWatchdogTimer;
  Timer? _resumeSafetyTimer;
  Timer? _errorDebounceTimer;
  Duration? _pendingSeekPosition;
  int _accumulatedSeekDelta = 0;
  final List<StreamSubscription> _subscriptions = [];

  String? _errorMessage;
  bool _isExiting = false;
  bool _showOsd = false;
  bool _isPlaying = true;
  bool _autoSwitchEnabled = true;
  bool _isBuffering = false;

  int? _currentSeason;
  int? _currentEpisode;
  List<SeasonSummary> _seasonsList = [];
  TvSeason? _currentDrawerSeason;
  bool _isLoadingDrawerEpisodeStreams = false;
  StreamSubscription<StreamProgressEvent>? _drawerSseSubscription;
  final Set<String> _failedStreamUrls = {};
  bool _isSwitchingStream = false;
  SourceOrchestrator? _drawerOrchestrator;

  // Subtitles & Audio
  List<SubtitleTrackInfo> _subtitles = [];
  List<SubtitleTrackInfo> _currentStreamSubtitles = [];
  List<SubtitleTrackInfo> _backendSubtitles = [];
  SubtitleTrackInfo? _selectedSubtitle;
  bool _userManuallySelectedSubtitle = false;
  bool _isLoadingSubtitles = false;
  double _subtitleFontSize = 42.0;
  double _subtitleDelaySeconds = 0.0;
  bool _tamilAudioSelectedForCurrentMedia = false;
  bool _userManuallySelectedAudio = false;
  DateTime? _lastBackPressTime;

  late String _currentStreamUrl;
  late String _currentQuality;
  late String _currentProvider;
  Map<String, String>? _currentHeaders;
  List<StreamSource> _availableStreams = [];
  final ValueNotifier<List<StreamSource>> _streamsNotifier = ValueNotifier(const []);
  bool _useSoftwareVideoFallback = false;
  bool _triedSoftwareFallbackForCurrentUrl = false;
  Duration? _pendingResumePosition;
  bool _isResumeSeekDispatched = false;
  bool _surfaceAttachedForCurrentPlayer = false;
  int _resumeSeekAttempts = 0;
  int _playerEpoch = 0;
  int _lastLoggedPositionSecond = -1;

  Map<String, String> get _requestHeaders {
    return {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      if (_currentHeaders != null) ..._currentHeaders!,
    };
  }

  @override
  void initState() {
    super.initState();
    _currentStreamUrl = widget.streamUrl;
    _currentQuality = widget.quality;
    _currentProvider = widget.provider;
    _currentHeaders = widget.headers;
    _availableStreams = widget.availableStreams != null ? List<StreamSource>.from(widget.availableStreams!) : [];
    _streamsNotifier.value = List.unmodifiable(_availableStreams);
    _currentStreamSubtitles = _resolveInitialStreamSubtitles();
    _currentSeason = widget.mediaType == 'tv' ? (widget.season ?? 1) : widget.season;
    _currentEpisode = widget.mediaType == 'tv' ? (widget.episode ?? 1) : widget.episode;
    _seasonsList = widget.seasons ?? [];

    if (widget.initialPositionSeconds > 0) {
      _pendingResumePosition = Duration(seconds: widget.initialPositionSeconds);
    }

    debugPrint('[PLAYER_DEBUG] initState: title="${widget.movieTitle}", imdbId="${widget.imdbId}", tmdbId=${widget.tmdbId}, initialPositionSeconds=${widget.initialPositionSeconds}, pendingResume=$_pendingResumePosition, quality=${widget.quality}, provider=${widget.provider}, url=${_currentStreamUrl.split("?").first}');

    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    _createPlayerAndController();

    StorageService.instance.getSubtitleFontSize(defaultSize: 42.0).then((size) {
      if (mounted) setState(() => _subtitleFontSize = size.clamp(28.0, 68.0));
    });

    _initPlayerListenersAndOpen();
  }

  void _createPlayerAndController() {
    _surfaceAttachedForCurrentPlayer = false;
    final expectedEpoch = _playerEpoch;
    final useSw = _useSoftwareVideoFallback;
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 16 * 1024 * 1024,
      ),
    );
    _configureHardwareAndBuffer(player, useSoftwareFallback: useSw);
    _player = player;
    final controller = VideoController(
      player,
      configuration: isAndroid
          ? (useSw
              ? const VideoControllerConfiguration(
                  enableHardwareAcceleration: false,
                  vo: 'gpu',
                  hwdec: 'no',
                )
              : const VideoControllerConfiguration(
                  enableHardwareAcceleration: true,
                  vo: 'mediacodec_embed',
                  hwdec: 'mediacodec',
                ))
          : VideoControllerConfiguration(
              enableHardwareAcceleration: !useSw,
            ),
    );
    _videoController = controller;
    _waitForSurfaceAttachAndSyncResume(controller, expectedEpoch);
  }

  Future<void> _waitForSurfaceAttachAndSyncResume(VideoController controller, int expectedEpoch) async {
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
        // Wait for AndroidVideoController.widListener (which calls player.seek(Duration.zero)) to finish.
        await dyn.lock.synchronized(() async {});
      }
    } catch (_) {}

    if (!mounted || expectedEpoch != _playerEpoch) return;
    _surfaceAttachedForCurrentPlayer = true;
    debugPrint('[PLAYER_DEBUG] Surface attached & widListener settled (epoch=$expectedEpoch, pendingResume=$_pendingResumePosition)');
    if (_pendingResumePosition != null && !_isSwitchingStream) {
      _isResumeSeekDispatched = false;
      _resumeSeekAttempts = 0;
      final dur = _player.state.duration;
      if (dur > Duration.zero) {
        _checkAndTriggerResumeSeek(dur);
      }
    }
  }

  void _setPlayerPropertySafe(dynamic platform, String key, String value) {
    try {
      final res = platform?.setProperty(key, value);
      if (res is Future) res.catchError((_) {});
    } catch (_) {}
  }

  void _configureHardwareAndBuffer(Player player, {bool useSoftwareFallback = false}) {
    final p = player.platform as dynamic;
    if (p == null) return;
    _setPlayerPropertySafe(p, 'vd-lavc-threads', '4');
    _setPlayerPropertySafe(p, 'framedrop', 'vo');
    _setPlayerPropertySafe(p, 'video-sync', 'audio');
    _setPlayerPropertySafe(p, 'demuxer-readahead-secs', '30');
    _setPlayerPropertySafe(p, 'demuxer-max-bytes', '${32 * 1024 * 1024}');
    _setPlayerPropertySafe(p, 'demuxer-max-back-bytes', '${8 * 1024 * 1024}');
    _setPlayerPropertySafe(p, 'network-timeout', '45');
    _setPlayerPropertySafe(p, 'audio-channels', 'auto-safe');
    _setPlayerPropertySafe(
      p,
      'demuxer-lavf-o',
      'reconnect=1,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx,reconnect_delay_max=10',
    );
    _setPlayerPropertySafe(
      p,
      'stream-lavf-o',
      'reconnect=1,reconnect_on_network_error=1,reconnect_delay_max=10',
    );
    if (useSoftwareFallback) {
      _setPlayerPropertySafe(p, 'scale', 'bilinear');
      _setPlayerPropertySafe(p, 'cscale', 'bilinear');
      _setPlayerPropertySafe(p, 'dscale', 'bilinear');
      _setPlayerPropertySafe(p, 'sws-scaler', 'fast-bilinear');
      _setPlayerPropertySafe(p, 'opengl-pbo', 'yes');
      _setPlayerPropertySafe(p, 'vd-lavc-skiploopfilter', 'nonref');
    }
  }

  void _startPlaybackWatchdog() {
    _playbackWatchdogTimer?.cancel();
    _playbackWatchdogTimer = Timer(const Duration(seconds: 20), () {
      if (mounted && _isPlaying && _player.state.position == Duration.zero && _player.state.buffer == Duration.zero) {
        _handlePlaybackFailure('Stream stalled: audio/video failed to decode within 20 seconds');
      }
    });
  }

  void _cancelPlaybackWatchdog() {
    _playbackWatchdogTimer?.cancel();
    _playbackWatchdogTimer = null;
  }

  void _checkAndTriggerResumeSeek(Duration dur) {
    if (_pendingResumePosition == null || _isResumeSeekDispatched || _isSwitchingStream) return;
    if (!_surfaceAttachedForCurrentPlayer) return;
    if (dur <= Duration.zero) return;

    final target = _pendingResumePosition!;
    if (target <= Duration.zero || target >= dur) {
      _pendingResumePosition = null;
      _isResumeSeekDispatched = false;
      _resumeSeekAttempts = 0;
      return;
    }

    final pos = _player.state.position;
    if ((pos - target).inSeconds.abs() <= 5) {
      _finishResume(target, notify: true);
      return;
    }

    if (_resumeSeekAttempts >= 4) {
      debugPrint('[PLAYER_DEBUG] Max resume seek attempts reached at pos=$pos. Clearing pending target $target');
      _finishResume(null, notify: false);
      return;
    }

    _isResumeSeekDispatched = true;
    _resumeSeekAttempts++;
    final expectedEpoch = _playerEpoch;
    debugPrint('[PLAYER_DEBUG] Triggering seek attempt #$_resumeSeekAttempts to $target (pos=$pos, dur=$dur)');
    _player.seek(target).catchError((e) {
      debugPrint('[PLAYER_DEBUG] Seek error: $e');
    });

    _resumeSafetyTimer?.cancel();
    _resumeSafetyTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted || expectedEpoch != _playerEpoch) return;
      if (_pendingResumePosition == null) return;
      _isResumeSeekDispatched = false;
      final currentDur = _player.state.duration;
      if (_resumeSeekAttempts >= 4) {
        _finishResume(null, notify: false);
      } else if (currentDur > Duration.zero) {
        _checkAndTriggerResumeSeek(currentDur);
      }
    });
  }

  void _finishResume(Duration? target, {required bool notify}) {
    _resumeSafetyTimer?.cancel();
    _pendingResumePosition = null;
    _isResumeSeekDispatched = false;
    _resumeSeekAttempts = 0;
    if (mounted && _isBuffering && !_player.state.buffering) {
      setState(() => _isBuffering = false);
    }
    if (notify && target != null) {
      _hudController.triggerInfo('Resumed from ${_formatDuration(target.inSeconds)}');
    }
    _autoSelectTamilAudio(_player.state.tracks.audio);
    _mergeEmbeddedSubtitles();
  }

  Future<void> _initPlayerListenersAndOpen() async {
    final activeEpoch = _playerEpoch;
    final activePlayer = _player;

    if (_pendingResumePosition == null && (widget.imdbId.isNotEmpty || (widget.tmdbId != null && widget.tmdbId! > 0))) {
      try {
        debugPrint('[PLAYER_DEBUG] Querying StorageService: imdbId="${widget.imdbId}", tmdbId=${widget.tmdbId}');
        if (widget.mediaType == 'tv' && _currentSeason != null && _currentEpisode != null) {
          final epProg = await StorageService.instance.getEpisodeProgress(
            widget.imdbId,
            tmdbId: widget.tmdbId,
            season: _currentSeason!,
            episode: _currentEpisode!,
          );
          if (!mounted || activeEpoch != _playerEpoch) return;
          if (epProg != null && !epProg.isCompleted && epProg.progress < 0.92 && epProg.positionMs >= 10000) {
            _pendingResumePosition = Duration(milliseconds: epProg.positionMs);
          }
        } else {
          final entry = await StorageService.instance.getContinueWatchingEntry(
            widget.imdbId,
            tmdbId: widget.tmdbId,
          );
          if (!mounted || activeEpoch != _playerEpoch) return;
          debugPrint('[PLAYER_DEBUG] StorageService result: found=${entry != null}, pos=${entry?.positionMs}ms, progress=${entry?.progress}, isTv=${entry?.isTv}, s=${entry?.season}, e=${entry?.episode}');
          if (entry != null && entry.progress < 0.92 && entry.positionMs >= 10000) {
            _pendingResumePosition = Duration(milliseconds: entry.positionMs);
          }
        }
      } catch (e) {
        debugPrint('[PLAYER_DEBUG] StorageService query error: $e');
      }
    }
    debugPrint('[PLAYER_DEBUG] Effective _pendingResumePosition = $_pendingResumePosition');

    try {
      final savedDelay = await StorageService.instance.getSubtitleDelay(
        widget.imdbId,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
      );
      if (!mounted || activeEpoch != _playerEpoch) return;
      _subtitleDelaySeconds = savedDelay;
      if (savedDelay != 0.0) {
        _setPlayerPropertySafe(activePlayer.platform, 'sub-delay', savedDelay.toStringAsFixed(3));
      }
      debugPrint('[PLAYER_DEBUG] Loaded subtitle delay: ${savedDelay}s');
    } catch (e) {
      debugPrint('[PLAYER_DEBUG] Subtitle delay load error: $e');
    }

    _subscriptions.add(
      activePlayer.stream.position.listen((pos) {
        if (!mounted || activeEpoch != _playerEpoch || _isSwitchingStream) return;
        final dur = activePlayer.state.duration;
        if (pos > Duration.zero) {
          _cancelPlaybackWatchdog();
        }
        if (!_useSoftwareVideoFallback &&
            !_triedSoftwareFallbackForCurrentUrl &&
            pos > const Duration(seconds: 3) &&
            activePlayer.state.playing &&
            dur > Duration.zero &&
            activePlayer.state.width == null &&
            activePlayer.state.videoParams.dw == null &&
            activePlayer.state.tracks.video.any((v) => v.id != 'no' && v.id != 'auto')) {
          _trySoftwareVideoFallback();
          return;
        }
        if (dur > Duration.zero) {
          if (_isBuffering && !activePlayer.state.buffering && _pendingResumePosition == null) {
            setState(() => _isBuffering = false);
          }
          if (_pendingResumePosition != null && _surfaceAttachedForCurrentPlayer) {
            if (!_isResumeSeekDispatched) {
              _checkAndTriggerResumeSeek(dur);
            } else if ((pos - _pendingResumePosition!).inSeconds.abs() <= 5) {
              _finishResume(_pendingResumePosition, notify: true);
            }
          }
        }

        if (_pendingResumePosition != null || pos.inSeconds != _lastLoggedPositionSecond) {
          _lastLoggedPositionSecond = pos.inSeconds;
          if (_pendingResumePosition != null || pos.inSeconds % 10 == 0) {
            debugPrint('[PLAYER_DEBUG] pos: ${_formatDuration(pos.inSeconds)} / ${_formatDuration(dur.inSeconds)} (pendingResume=$_pendingResumePosition, buf=${activePlayer.state.buffering})');
          }
        }

        if (_showOsd) {
          _positionNotifier.value = pos;
        }
      }),
    );
    _subscriptions.add(
      activePlayer.stream.duration.listen((dur) {
        if (!mounted || activeEpoch != _playerEpoch) return;
        debugPrint('[PLAYER_DEBUG] Duration updated: $dur');
        _durationNotifier.value = dur;
        if (dur > Duration.zero && _isSwitchingStream) {
          debugPrint('[PLAYER_DEBUG] New stream duration detected ($dur). Clearing _isSwitchingStream');
          _isSwitchingStream = false;
        }
        if (dur > Duration.zero && _pendingResumePosition != null && !_isResumeSeekDispatched && !_isSwitchingStream) {
          _checkAndTriggerResumeSeek(dur);
        }
      }),
    );
    _subscriptions.add(
      activePlayer.stream.buffer.listen((buf) {
        if (!mounted || activeEpoch != _playerEpoch) return;
        if (_showOsd) {
          _bufferNotifier.value = buf;
        }
      }),
    );
    _subscriptions.add(
      activePlayer.stream.playing.listen((playing) {
        if (!mounted || activeEpoch != _playerEpoch) return;
        debugPrint('[PLAYER_DEBUG] Playing state changed: $playing');
        if (_isPlaying != playing) {
          setState(() => _isPlaying = playing);
          if (!playing) {
            _cancelPlaybackWatchdog();
          }
        }
      }),
    );
    _subscriptions.add(
      activePlayer.stream.buffering.listen((buffering) {
        if (!mounted || activeEpoch != _playerEpoch) return;
        debugPrint('[PLAYER_DEBUG] Buffering state changed: $buffering');
        if (_isBuffering != buffering) {
          setState(() => _isBuffering = buffering);
        }
      }),
    );
    _subscriptions.add(
      activePlayer.stream.completed.listen((completed) {
        if (!completed || !mounted || activeEpoch != _playerEpoch || _isSwitchingStream) return;
        final dur = activePlayer.state.duration;
        final pos = activePlayer.state.position;
        debugPrint('[PLAYER_DEBUG] Completed event: completed=$completed, pos=$pos, dur=$dur, isSwitching=$_isSwitchingStream');
        if (dur > const Duration(seconds: 30) && pos >= dur - const Duration(seconds: 20)) {
          debugPrint('[PLAYER_DEBUG] Legitimate end of media reached. Marking completed.');
          if (widget.imdbId.isNotEmpty || (widget.tmdbId != null && widget.tmdbId! > 0)) {
            final entry = ContinueWatchingEntry(
              imdbId: widget.imdbId,
              tmdbId: widget.tmdbId,
              title: widget.movieTitle,
              posterPath: widget.posterPath,
              backdropPath: widget.backdropPath,
              mediaType: widget.mediaType,
              season: _currentSeason,
              episode: _currentEpisode,
              positionMs: dur.inMilliseconds,
              durationMs: dur.inMilliseconds,
              updatedAt: DateTime.now(),
              overview: widget.overview,
              releaseDate: widget.releaseDate,
              ratingScore: widget.ratingScore,
              voteCount: widget.voteCount,
              genres: widget.genres,
              originalLanguage: widget.originalLanguage,
            );
            StorageService.instance.markCompleted(
              entry,
              seasons: _seasonsList,
              seriesStatus: widget.seriesStatus,
              isOngoing: widget.isOngoing,
            );
          }
          _exitPlayer();
        } else {
          debugPrint('[PLAYER_DEBUG] Ignored premature completed event (pos=$pos < dur=$dur - 20s)');
        }
      }),
    );
    _subscriptions.add(
      activePlayer.stream.error.listen((err) {
        if (!mounted || activeEpoch != _playerEpoch || err.isEmpty || _isSwitchingStream) return;
        debugPrint('[PLAYER_DEBUG] Player error: $err');
        if (!_triedSoftwareFallbackForCurrentUrl && _isCodecOrHwdecError(err)) {
          _trySoftwareVideoFallback();
          return;
        }
        _errorDebounceTimer?.cancel();
        _errorDebounceTimer = Timer(const Duration(milliseconds: 3500), () {
          if (!mounted || activeEpoch != _playerEpoch || _isSwitchingStream) return;
          if (!activePlayer.state.playing && activePlayer.state.buffering) {
            _handlePlaybackFailure(err);
          }
        });
      }),
    );
    _subscriptions.add(
      activePlayer.stream.tracks.listen((tracks) {
        if (!mounted || activeEpoch != _playerEpoch) return;
        debugPrint('[PLAYER_DEBUG] Tracks discovered: audio=${tracks.audio.length}, sub=${tracks.subtitle.length}');
        if (_isSwitchingStream || _isResumeSeekDispatched || _pendingResumePosition != null) return;
        _autoSelectTamilAudio(tracks.audio);
        _mergeEmbeddedSubtitles();
      }),
    );

    try {
      _startPlaybackWatchdog();
      _tamilAudioSelectedForCurrentMedia = false;
      _userManuallySelectedSubtitle = false;
      _userManuallySelectedAudio = false;
      debugPrint('[PLAYER_DEBUG] Opening stream: url=${_currentStreamUrl.split("?").first}, resumeTarget=$_pendingResumePosition');
      await activePlayer.open(
        Media(
          _currentStreamUrl,
          httpHeaders: _requestHeaders,
        ),
        play: true,
      );
      if (!mounted || activeEpoch != _playerEpoch) return;
      debugPrint('[PLAYER_DEBUG] _player.open returned successfully');
    } catch (e) {
      debugPrint('[PLAYER_DEBUG] _player.open exception: $e');
      if (mounted && activeEpoch == _playerEpoch) {
        await _handlePlaybackFailure(e.toString());
      }
      return;
    }

    if (!mounted || activeEpoch != _playerEpoch) return;
    _loadSubtitlesAsync();
    _progressSaveTimer?.cancel();
    _progressSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && activeEpoch == _playerEpoch) _mainFocusNode.requestFocus();
    });
  }

  List<SubtitleTrackInfo> _resolveInitialStreamSubtitles() {
    if (widget.initialSubtitles != null && widget.initialSubtitles!.isNotEmpty) {
      return List<SubtitleTrackInfo>.from(widget.initialSubtitles!);
    }
    for (final s in _availableStreams) {
      if (s.url == _currentStreamUrl && s.subtitles.isNotEmpty) {
        return List<SubtitleTrackInfo>.from(s.subtitles);
      }
    }
    return [];
  }

  static int _autoPriorityRank(SubtitleTrackInfo track) {
    if (track.isFromStream) return track.isDefault ? 0 : 1;
    if (track.isEmbedded) return 2;
    return 3;
  }

  List<SubtitleTrackInfo> _getEmbeddedSubtitles() {
    final embedded = <SubtitleTrackInfo>[];
    for (final t in _player.state.tracks.subtitle) {
      if (t.id == 'no' || t.id == 'auto' || t.uri) continue;
      final lang = t.language?.trim() ?? '';
      final title = t.title?.trim() ?? '';
      final name = title.isNotEmpty
          ? title
          : (lang.isNotEmpty ? lang.toUpperCase() : 'Track ${t.id}');
      embedded.add(SubtitleTrackInfo(
        id: t.id,
        name: name,
        language: lang.isNotEmpty ? lang : 'Unknown',
        url: '',
        popularity: 1000,
      ));
    }
    return embedded;
  }

  Future<void> _mergeEmbeddedSubtitles() async {
    final embedded = _getEmbeddedSubtitles();
    if (embedded.isEmpty && _currentStreamSubtitles.isEmpty) return;

    final existingIds = _subtitles.where((s) => s.isEmbedded).map((s) => s.id).toSet();
    final hasNewEmbedded = embedded.any((s) => !existingIds.contains(s.id));
    if (!hasNewEmbedded && _subtitles.isNotEmpty) return;

    final prefSub = await AppSettingsService.instance.getPreferredSubtitleLanguage();
    final prefClean = prefSub.toLowerCase();

    final sorted = SubtitleTrackInfo.mergeAndPrioritize(
      streamSubtitles: _currentStreamSubtitles,
      embeddedSubtitles: embedded,
      backendSubtitles: _backendSubtitles,
      preferredLanguage: prefSub,
    );

    if (mounted) {
      setState(() {
        _subtitles = sorted;
      });
      await _autoSelectSubtitle(sorted, prefClean: prefClean);
    }
  }

  Future<void> _loadSubtitlesAsync() async {
    setState(() => _isLoadingSubtitles = true);
    try {
      final prefSub = await AppSettingsService.instance.getPreferredSubtitleLanguage();
      final prefClean = prefSub.toLowerCase();

      if (_currentStreamSubtitles.isNotEmpty || _getEmbeddedSubtitles().isNotEmpty) {
        final initialSorted = SubtitleTrackInfo.mergeAndPrioritize(
          streamSubtitles: _currentStreamSubtitles,
          embeddedSubtitles: _getEmbeddedSubtitles(),
          backendSubtitles: _backendSubtitles,
          preferredLanguage: prefSub,
        );
        if (mounted) {
          setState(() => _subtitles = initialSorted);
          await _autoSelectSubtitle(initialSorted, prefClean: prefClean);
        }
      }

      List<SubtitleTrackInfo> backendTracks = [];
      if (widget.imdbId.isNotEmpty) {
        try {
          backendTracks = await ApiClient.instance.getSubtitles(
            widget.mediaType,
            widget.imdbId,
            season: _currentSeason,
            episode: _currentEpisode,
          );
        } catch (_) {}
      }
      if (!mounted) return;

      _backendSubtitles = backendTracks;
      final sortedTracks = SubtitleTrackInfo.mergeAndPrioritize(
        streamSubtitles: _currentStreamSubtitles,
        embeddedSubtitles: _getEmbeddedSubtitles(),
        backendSubtitles: _backendSubtitles,
        preferredLanguage: prefSub,
      );

      setState(() {
        _subtitles = sortedTracks;
        _isLoadingSubtitles = false;
      });
      await _autoSelectSubtitle(sortedTracks, prefClean: prefClean);
    } catch (_) {
      if (mounted) setState(() => _isLoadingSubtitles = false);
    }
  }

  bool _matchesSubLang(SubtitleTrackInfo track, String targetLang) {
    if (targetLang.isEmpty || targetLang == 'off' || targetLang == 'none') return false;
    final lang = track.language.toLowerCase();
    final label = track.label.toLowerCase();
    return lang == targetLang ||
        (targetLang.length >= 2 && lang.startsWith(targetLang.substring(0, 2))) ||
        label.contains(targetLang);
  }

  Future<void> _autoSelectSubtitle(List<SubtitleTrackInfo> tracks, {required String prefClean}) async {
    if (_userManuallySelectedSubtitle || tracks.isEmpty) return;
    if (prefClean == 'off' || prefClean == 'none') return;

    final target = tracks.where((t) => _matchesSubLang(t, prefClean)).firstOrNull;
    if (target == null) return;

    if (_selectedSubtitle != null) {
      if (_selectedSubtitle!.id == target.id && _selectedSubtitle!.url == target.url) return;
      if (_matchesSubLang(_selectedSubtitle!, prefClean) &&
          _autoPriorityRank(_selectedSubtitle!) <= _autoPriorityRank(target)) {
        return;
      }
    }

    if (!mounted || _userManuallySelectedSubtitle) return;
    setState(() {
      _selectedSubtitle = target;
    });

    try {
      if (target.isEmbedded) {
        final mkTrack = _player.state.tracks.subtitle.firstWhere(
          (t) => t.id == target.id,
          orElse: () => SubtitleTrack.no(),
        );
        if (_player.state.track.subtitle.id != mkTrack.id) {
          await _player.setSubtitleTrack(mkTrack);
        }
      } else {
        await _player.setSubtitleTrack(
          SubtitleTrack.uri(
            target.url,
            title: target.label,
            language: target.language,
          ),
        );
      }
      if (_subtitleDelaySeconds != 0.0) {
        _setPlayerPropertySafe(_player.platform, 'sub-delay', _subtitleDelaySeconds.toStringAsFixed(3));
      }
      if (mounted) {
        _hudController.triggerSubtitle('Subtitles: ${target.label}');
      }
    } catch (_) {}
  }

  void _saveProgress() {
    if (_pendingResumePosition != null || _isResumeSeekDispatched || _isSwitchingStream) {
      debugPrint('[PLAYER_DEBUG] _saveProgress skipped: currently seeking to resume position or switching stream');
      return;
    }

    final posMs = _player.state.position.inMilliseconds;
    final durMs = _player.state.duration.inMilliseconds;

    if (durMs > 30000 && (widget.imdbId.isNotEmpty || (widget.tmdbId != null && widget.tmdbId! > 0))) {
      final entry = ContinueWatchingEntry(
        imdbId: widget.imdbId,
        tmdbId: widget.tmdbId,
        title: widget.movieTitle,
        posterPath: widget.posterPath,
        backdropPath: widget.backdropPath,
        mediaType: widget.mediaType,
        season: _currentSeason,
        episode: _currentEpisode,
        positionMs: posMs,
        durationMs: durMs,
        updatedAt: DateTime.now(),
        overview: widget.overview,
        releaseDate: widget.releaseDate,
        ratingScore: widget.ratingScore,
        voteCount: widget.voteCount,
        genres: widget.genres,
        originalLanguage: widget.originalLanguage,
      );

      final progress = posMs / durMs;
      if (progress >= 0.92) {
        debugPrint('[PLAYER_DEBUG] _saveProgress: markCompleted (progress=${(progress * 100).toStringAsFixed(1)}%)');
        StorageService.instance.markCompleted(
          entry,
          seasons: _seasonsList,
          seriesStatus: widget.seriesStatus,
          isOngoing: widget.isOngoing,
        );
      } else if (posMs >= 10000) {
        debugPrint('[PLAYER_DEBUG] _saveProgress: saved posMs=$posMs (${_formatDuration(posMs ~/ 1000)}), durMs=$durMs, playing=${_player.state.playing}');
        StorageService.instance.saveContinueWatching(entry);
      } else {
        debugPrint('[PLAYER_DEBUG] _saveProgress skipped: posMs=$posMs < 10000ms');
      }
    } else {
      debugPrint('[PLAYER_DEBUG] _saveProgress skipped: durMs=$durMs <= 30000ms or invalid id');
    }
  }

  // --- TV OSD HUD Control ---

  void _showOsdControls([FocusNode? targetFocus]) {
    setState(() => _showOsd = true);
    _positionNotifier.value = _player.state.position;
    _durationNotifier.value = _player.state.duration;
    _bufferNotifier.value = _player.state.buffer;
    _resetOsdTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        (targetFocus ?? _playPauseButtonFocus).requestFocus();
      }
    });
  }

  void _hideOsdControls() {
    _osdHideTimer?.cancel();
    setState(() => _showOsd = false);
    _mainFocusNode.requestFocus();
  }

  void _resetOsdTimer() {
    _osdHideTimer?.cancel();
    // Auto-hide after 4 seconds of inactivity
    _osdHideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showOsd) {
        _hideOsdControls();
      }
    });
  }

  void _autoSelectTamilAudio(List<AudioTrack> tracks) async {
    if (_tamilAudioSelectedForCurrentMedia || _userManuallySelectedAudio || tracks.isEmpty) return;
    final activeEpoch = _playerEpoch;
    final prefLang = await AppSettingsService.instance.getPreferredAudioLanguage();
    if (!mounted || activeEpoch != _playerEpoch || _tamilAudioSelectedForCurrentMedia || _userManuallySelectedAudio) return;
    final prefClean = prefLang.trim().toLowerCase();
    if (prefClean.isEmpty) return;

    for (final track in tracks) {
      if (track.id == 'no' || track.id == 'auto') continue;
      final lang = track.language?.trim().toLowerCase() ?? '';
      final title = track.title?.trim().toLowerCase() ?? '';
      final matches = lang == prefClean ||
          (prefClean.length >= 3 && lang == prefClean.substring(0, 3)) ||
          (prefClean.length >= 2 && lang == prefClean.substring(0, 2)) ||
          title.contains(prefClean);
      if (matches) {
        _tamilAudioSelectedForCurrentMedia = true;
        if (_player.state.track.audio.id != track.id) {
          _player.setAudioTrack(track);
        }
        _hudController.triggerInfo('Audio: $prefLang');
        break;
      }
    }
  }

  bool _handleBackAction() {
    final now = DateTime.now();
    if (_lastBackPressTime != null && now.difference(_lastBackPressTime!).inMilliseconds < 400) {
      return true;
    }
    _lastBackPressTime = now;

    if (_showOsd) {
      _hideOsdControls();
      return true;
    } else {
      _exitPlayer();
      return true;
    }
  }

  // --- Remote D-Pad Navigation & Shortcuts ---

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    // Back key
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.backspace) {
      _handleBackAction();
      return KeyEventResult.handled;
    }

    // Play / Pause toggle on D-pad Center or remote media keys
    if (TvShortcuts.isActivateKey(key) ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      if (_showOsd) _resetOsdTimer();
      if (key == LogicalKeyboardKey.mediaPlay) {
        _player.play();
        _hudController.triggerPlay();
      } else if (key == LogicalKeyboardKey.mediaPause) {
        _player.pause();
        _hudController.triggerPause();
      } else {
        final wasPlaying = _player.state.playing;
        _player.playOrPause();
        if (wasPlaying) {
          _hudController.triggerPause();
        } else {
          _hudController.triggerPlay();
        }
      }
      return KeyEventResult.handled;
    }

    // D-Pad Up / Down toggles OSD
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      if (!_showOsd) {
        _showOsdControls(_playPauseButtonFocus);
        return KeyEventResult.handled;
      }
    }

    // D-Pad Left / Right seeks -10s / +10s (media rewind/ff work even with OSD open)
    if (key == LogicalKeyboardKey.mediaRewind ||
        (key == LogicalKeyboardKey.arrowLeft && !_showOsd)) {
      if (_showOsd) _resetOsdTimer();
      _seekDelta(-1);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaFastForward ||
        (key == LogicalKeyboardKey.arrowRight && !_showOsd)) {
      if (_showOsd) _resetOsdTimer();
      _seekDelta(1);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _seekDelta(int direction) {
    const step = 10;
    _accumulatedSeekDelta += (step * direction);

    final current = _pendingSeekPosition ?? _player.state.position;
    final duration = _player.state.duration;
    final target = current + Duration(seconds: step * direction);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (duration > Duration.zero && target > duration ? duration : target);

    _pendingSeekPosition = clamped;
    _positionNotifier.value = clamped;
    _hudController.triggerSeek(
      deltaSeconds: _accumulatedSeekDelta,
      targetTime: _formatDuration(clamped.inSeconds),
    );

    _seekCommitTimer?.cancel();
    final expectedEpoch = _playerEpoch;
    _seekCommitTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || expectedEpoch != _playerEpoch) return;
      if (_pendingSeekPosition != null) {
        _player.seek(_pendingSeekPosition!);
        _pendingSeekPosition = null;
        _accumulatedSeekDelta = 0;
      }
    });
  }

  // --- In-Player Dialogs ---

  void _showSubtitleDialog() async {
    _hideOsdControls();
    final prefSub = await AppSettingsService.instance.getPreferredSubtitleLanguage();
    final prefClean = prefSub.toLowerCase();
    final embedded = _getEmbeddedSubtitles();
    if (embedded.isNotEmpty) {
      final existingIds = _subtitles.where((s) => s.isEmbedded).map((s) => s.id).toSet();
      final newEmbedded = embedded.where((s) => !existingIds.contains(s.id)).toList();
      if (newEmbedded.isNotEmpty) {
        _subtitles = SubtitleTrackInfo.mergeAndPrioritize(
          streamSubtitles: _currentStreamSubtitles,
          embeddedSubtitles: embedded,
          backendSubtitles: _backendSubtitles,
          preferredLanguage: prefSub,
        );
      }
    }
    if (!_userManuallySelectedSubtitle && _subtitles.isNotEmpty) {
      await _autoSelectSubtitle(_subtitles, prefClean: prefClean);
    }
    if (!mounted) return;

    final result = await SubtitlePickerDialog.show(
      context: context,
      subtitles: _subtitles,
      selectedSubtitle: _selectedSubtitle,
      isLoading: _isLoadingSubtitles,
      initialFontSize: _subtitleFontSize,
      initialDelaySeconds: _subtitleDelaySeconds,
      onFontSizeChanged: (newSize) {
        setState(() => _subtitleFontSize = newSize);
        StorageService.instance.setSubtitleFontSize(newSize);
      },
      onDelayChanged: (newDelay) {
        _subtitleDelaySeconds = newDelay;
        if (widget.imdbId.isNotEmpty) {
          StorageService.instance.setSubtitleDelay(
            widget.imdbId,
            newDelay,
            mediaType: widget.mediaType,
            season: _currentSeason,
            episode: _currentEpisode,
          );
        }
        try {
          (_player.platform as dynamic).setProperty('sub-delay', newDelay.toString());
        } catch (_) {}
      },
    );

    if (result != null && mounted) {
      _userManuallySelectedSubtitle = true;
      if (result.isOff) {
        _selectedSubtitle = null;
        await _player.setSubtitleTrack(SubtitleTrack.no());
        _hudController.triggerSubtitle('Subtitles: Off');
      } else if (result.track != null) {
        _selectedSubtitle = result.track;
        try {
          if (result.track!.isEmbedded) {
            final mkTrack = _player.state.tracks.subtitle.firstWhere(
              (t) => t.id == result.track!.id,
              orElse: () => SubtitleTrack.no(),
            );
            await _player.setSubtitleTrack(mkTrack);
          } else {
            await _player.setSubtitleTrack(
              SubtitleTrack.uri(
                result.track!.url,
                title: result.track!.label,
                language: result.track!.language,
              ),
            );
          }
          if (_subtitleDelaySeconds != 0.0) {
            try {
              (_player.platform as dynamic).setProperty('sub-delay', _subtitleDelaySeconds.toString());
            } catch (_) {}
          }
          _hudController.triggerSubtitle('Subtitles: ${result.track!.label}');
        } catch (_) {
          _hudController.triggerSubtitle('Failed to load subtitle');
        }
      }
    }
    if (mounted) {
      _mainFocusNode.requestFocus();
    }
  }

  void _showAudioDialog() async {
    _hideOsdControls();
    final tracks = _player.state.tracks.audio
        .where((t) => t.id != 'no' && t.id != 'auto')
        .toList();
    final currentTrack = _player.state.track.audio;

    final selected = await AudioPickerDialog.show(
      context: context,
      tracks: tracks,
      selectedTrack: currentTrack,
    );

    if (selected != null && mounted) {
      _userManuallySelectedAudio = true;
      if (_player.state.track.audio.id != selected.id) {
        await _player.setAudioTrack(selected);
        if (mounted) {
          _hudController.triggerInfo('Audio: ${AudioPickerDialog.formatAudioTrackLabel(selected)}');
        }
      }
    }
    if (mounted) {
      _mainFocusNode.requestFocus();
    }
  }

  void _setAvailableStreams(List<StreamSource> streams) {
    _availableStreams = streams;
    _streamsNotifier.value = List.unmodifiable(streams);
  }

  void _showSourcesDialog() async {
    _hideOsdControls();
    _probeUnprobedAvailableStreams();
    final runtimeMins = _player.state.duration > Duration.zero ? _player.state.duration.inMinutes : null;
    final selected = await SourcesPickerDialog.show(
      context: context,
      streams: _availableStreams,
      streamsListenable: _streamsNotifier,
      currentStreamUrl: _currentStreamUrl,
      mediaType: widget.mediaType,
      imdbId: widget.imdbId,
      tmdbId: widget.tmdbId,
      title: widget.movieTitle,
      season: _currentSeason,
      episode: _currentEpisode,
      seasonData: _currentDrawerSeason?.seasonNumber == _currentSeason ? _currentDrawerSeason : null,
      genres: widget.genres,
      originalLanguage: widget.originalLanguage,
      runtimeMinutes: runtimeMins,
      failedStreamUrls: _failedStreamUrls,
      autoSwitchEnabled: _autoSwitchEnabled,
      onAutoSwitchChanged: (val) {
        if (mounted) setState(() => _autoSwitchEnabled = val);
      },
      onStreamsDiscovered: (streams) {
        if (mounted) setState(() => _setAvailableStreams(streams));
      },
    );

    if (selected != null && mounted) {
      if (selected.url != _currentStreamUrl) {
        _switchStream(selected, preservePosition: true);
      }
    }
    if (mounted) {
      _mainFocusNode.requestFocus();
    }
  }

  void _showEpisodesDialog() async {
    _hideOsdControls();
    if ((_currentDrawerSeason == null || _seasonsList.isEmpty) && widget.mediaType == 'tv') {
      await _loadDrawerSeasonEpisodes(_currentSeason ?? 1);
    }
    if (!mounted) return;

    final selected = await EpisodesPickerDialog.show(
      context: context,
      imdbId: widget.imdbId,
      tmdbId: widget.tmdbId,
      originalLanguage: widget.originalLanguage,
      currentSeason: _currentSeason ?? 1,
      currentEpisode: _currentEpisode,
      seasonsList: _seasonsList,
      initialSeason: _currentDrawerSeason,
      onSeasonChanged: (seasonNum) async {
        await _loadDrawerSeasonEpisodes(seasonNum);
        return _currentDrawerSeason;
      },
    );

    if (selected != null && mounted) {
      _selectEpisodeInDrawer(selected);
    }
    if (mounted) {
      _mainFocusNode.requestFocus();
    }
  }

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
    final currentSource = _availableStreams.cast<StreamSource?>().firstWhere(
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
    _hudController.triggerInfo('Switching to CPU video decoder...');
    await _switchStream(
      currentSource,
      preservePosition: true,
      preserveDecodeMode: true,
    );
    return true;
  }

  Future<void> _handlePlaybackFailure(String err) async {
    if (!mounted || _isSwitchingStream) return;
    if (!_triedSoftwareFallbackForCurrentUrl && _isCodecOrHwdecError(err)) {
      if (await _trySoftwareVideoFallback()) return;
    }
    _cancelPlaybackWatchdog();
    _failedStreamUrls.add(_currentStreamUrl);

    final isTimeout = err.toLowerCase().contains('timeout') ||
        err.toLowerCase().contains('12 seconds') ||
        err.toLowerCase().contains('20 seconds') ||
        err.toLowerCase().contains('stalled');

    final currentIdx = _availableStreams.indexWhere((s) => s.url == _currentStreamUrl);
    if (currentIdx != -1) {
      String badge = isTimeout ? 'Timeout' : 'Error';
      if (err.contains('403')) {
        badge = 'HTTP 403';
      } else if (err.contains('404')) {
        badge = 'HTTP 404';
      } else if (err.contains('503')) {
        badge = 'HTTP 503';
      } else if (err.toLowerCase().contains('codec') || err.toLowerCase().contains('decode')) {
        badge = 'Decode Error';
      } else if (err.toLowerCase().contains('network') || err.toLowerCase().contains('connection')) {
        badge = 'Network Error';
      }

      final updated = List<StreamSource>.from(_availableStreams);
      updated[currentIdx] = updated[currentIdx].copyWith(
        isFailed: true,
        failureReason: badge,
      );
      _setAvailableStreams(updated);
    }

    // Auto-stream fallback: Find next stream that has not failed
    if (!_autoSwitchEnabled) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Playback failed. Auto-switch is disabled.';
        });
      }
      return;
    }

    StreamSource? fallbackStream;
    for (final s in _availableStreams) {
      if (!_failedStreamUrls.contains(s.url) && !s.isFailed && s.url != _currentStreamUrl) {
        fallbackStream = s;
        break;
      }
    }

    if (fallbackStream != null) {
      _hudController.triggerInfo('Playback failed. Auto-switching to ${fallbackStream.provider} (${fallbackStream.quality})...');
      await _switchStream(fallbackStream, preservePosition: true);

      final runtimeMins = _player.state.duration > Duration.zero ? _player.state.duration.inMinutes : null;
      final unprobed = _availableStreams.where((s) => !_failedStreamUrls.contains(s.url) && s.url != fallbackStream!.url && s.headroomRatio == null).toList();
      if (unprobed.isNotEmpty) {
        StreamRanker.findNextFallback(unprobed, runtimeMinutes: runtimeMins).then((newFallback) {
          if (newFallback != null && mounted) {
            setState(() {
              final idx = _availableStreams.indexWhere((s) => s.url == newFallback.url);
              if (idx != -1) {
                _availableStreams[idx] = newFallback;
              } else {
                _availableStreams.add(newFallback);
              }
            });
          }
        });
      }
      _probeUnprobedAvailableStreams();
    } else {
      if (mounted) {
        setState(() {
          _errorMessage = 'Playback failed. No alternative streams available.';
        });
      }
    }
  }

  void _probeUnprobedAvailableStreams() {
    final unprobed = _availableStreams
        .where((s) => s.headroomRatio == null && !_failedStreamUrls.contains(s.url))
        .toList();
    if (unprobed.isEmpty) return;

    Future.microtask(() async {
      for (final stream in unprobed) {
        if (!mounted) break;
        if (_failedStreamUrls.contains(stream.url)) continue;

        final runtimeMins = _player.state.duration > Duration.zero ? _player.state.duration.inMinutes : null;
        final metrics = await StreamRanker.probeStream(
          stream,
          runtimeMinutes: runtimeMins,
          timeout: const Duration(milliseconds: 2500),
        );
        if (!mounted) break;

        final headroom = metrics?.headroomRatio ?? 0.0;
        setState(() {
          final updated = List<StreamSource>.from(_availableStreams);
          final idx = updated.indexWhere((s) => s.url == stream.url);
          if (idx != -1) {
            updated[idx] = stream.copyWith(headroomRatio: headroom);
            final active = updated.where((s) => !s.isFailed).toList()..sort(StreamRanker.compareBySpeed);
            final failed = updated.where((s) => s.isFailed).toList();
            _setAvailableStreams([...active, ...failed]);
          }
        });
      }
    });
  }

  Future<void> _switchStream(
    StreamSource stream, {
    bool preservePosition = true,
    bool preserveDecodeMode = false,
  }) async {
    if (_isSwitchingStream) return;
    _isSwitchingStream = true;
    final pos = preservePosition ? _player.state.position : Duration.zero;
    final resumeTarget = preservePosition
        ? (pos > const Duration(seconds: 5) ? pos : _pendingResumePosition)
        : null;

    debugPrint('[PLAYER_DEBUG] _switchStream (recreating player): newStream=${stream.quality} (${stream.provider}), preservePosition=$preservePosition, currentPos=$pos, resumeTarget=$resumeTarget');

    if (preservePosition && pos > const Duration(seconds: 5)) {
      _saveProgress();
    }

    _playbackWatchdogTimer?.cancel();
    _progressSaveTimer?.cancel();
    _seekCommitTimer?.cancel();
    _resumeSafetyTimer?.cancel();
    _errorDebounceTimer?.cancel();
    _pendingSeekPosition = null;
    _accumulatedSeekDelta = 0;
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();

    final oldPlayer = _player;
    _playerEpoch++;

    if (!mounted) {
      _isSwitchingStream = false;
      return;
    }

    try {
      if (!preserveDecodeMode) {
        _useSoftwareVideoFallback = false;
        _triedSoftwareFallbackForCurrentUrl = false;
      }
      _createPlayerAndController();

      setState(() {
        _currentStreamUrl = stream.url;
        _currentQuality = stream.quality;
        _currentProvider = stream.provider;
        _currentHeaders = stream.headers;
        _errorMessage = null;
        _isBuffering = true;
        _pendingResumePosition = resumeTarget;
        _isResumeSeekDispatched = false;
        _resumeSeekAttempts = 0;
        _tamilAudioSelectedForCurrentMedia = false;
        _userManuallySelectedAudio = false;
        _userManuallySelectedSubtitle = false;
        _selectedSubtitle = null;
        _subtitles.clear();
        _currentStreamSubtitles = List<SubtitleTrackInfo>.from(stream.subtitles);
        _backendSubtitles.clear();
      });

      // Dispose the previous player only after the frame swaps Video's ValueKey(_videoController).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        oldPlayer.stop().catchError((_) {}).whenComplete(() {
          oldPlayer.dispose().catchError((_) {});
        });
      });

      await _initPlayerListenersAndOpen();
      if (mounted) {
        _hudController.triggerInfo(
          preserveDecodeMode
              ? 'CPU decoder: ${stream.quality} (${stream.provider})'
              : 'Playing: ${stream.quality} (${stream.provider})',
        );
      }
    } finally {
      _isSwitchingStream = false;
    }
  }

  Future<void> _loadDrawerSeasonEpisodes([int? seasonNum]) async {
    final targetSeason = seasonNum ?? _currentSeason ?? 1;
    try {
      int? tmdbId = widget.tmdbId;
      if ((tmdbId == null || tmdbId == 0) && widget.imdbId.isNotEmpty) {
        final resolved = await ApiClient.instance.resolveMovies([widget.imdbId], mediaType: 'tv');
        if (resolved.isNotEmpty && resolved.first.tmdbId != null && resolved.first.tmdbId! > 0) {
          tmdbId = resolved.first.tmdbId;
        }
      }
      if (tmdbId != null && tmdbId > 0) {
        if (_seasonsList.isEmpty) {
          final details = await ApiClient.instance.getMovieDetails('tv', tmdbId);
          if (details.seasons.isNotEmpty && mounted) {
            setState(() {
              _seasonsList = details.seasons;
            });
          }
        }
        final season = await ApiClient.instance.getTvSeason(tmdbId, targetSeason);
        if (mounted) {
          setState(() {
            _currentDrawerSeason = season;
          });
        }
        return;
      }
    } catch (_) {}
  }

  Future<void> _selectEpisodeInDrawer(TvEpisode episode) async {
    if (_isLoadingDrawerEpisodeStreams) return;
    _drawerSseSubscription?.cancel();
    final seasonNum = _currentDrawerSeason?.seasonNumber ?? _currentSeason ?? 1;
    final epNum = episode.episodeNumber;

    setState(() {
      _isLoadingDrawerEpisodeStreams = true;
    });

    List<StreamSource> newStreams = [];
    final selectedStream = await StreamSelector.showModal(
      context: context,
      title: '${widget.movieTitle} S${seasonNum}E$epNum',
      imdbId: widget.imdbId,
      tmdbId: widget.tmdbId,
      mediaType: 'tv',
      season: seasonNum,
      episode: epNum,
      seasonData: _currentDrawerSeason,
      episodeData: episode,
      year: int.tryParse((widget.releaseDate ?? '').split('-').first),
      genres: widget.genres ?? const [],
      originalLanguage: widget.originalLanguage,
      autoPlay: true,
      onStreamsLoaded: (streams) {
        newStreams = streams;
      },
      onError: (err) {
        if (mounted) _hudController.triggerInfo('Failed to fetch streams: $err');
      },
    );

    if (!mounted) {
      _isLoadingDrawerEpisodeStreams = false;
      return;
    }

    setState(() {
      _isLoadingDrawerEpisodeStreams = false;
    });

    if (selectedStream != null || newStreams.isNotEmpty) {
      if (_player.state.position > const Duration(seconds: 5)) {
        _saveProgress();
      }
      final nextStream = selectedStream ?? newStreams.first;
      _currentSeason = seasonNum;
      _currentEpisode = epNum;
      _pendingResumePosition = null;
      _setAvailableStreams(newStreams.isNotEmpty ? newStreams : [nextStream]);
      _failedStreamUrls.clear();
      _hudController.triggerInfo('Playing S${seasonNum}E$epNum: ${episode.name}');
      await _switchStream(nextStream, preservePosition: false);
      _probeUnprobedAvailableStreams();
    } else {
      _hudController.triggerInfo('No streams available for S${seasonNum}E$epNum');
    }
  }

  // --- Hardware Guardrail: Single-pipeline decoder cleanup ---

  void _exitPlayer() {
    if (_isExiting) return;
    _isExiting = true;
    debugPrint('[PLAYER_DEBUG] _exitPlayer: pos=${_player.state.position}, dur=${_player.state.duration}, pendingResume=$_pendingResumePosition');
    _saveProgress();
    // Immediately stop hardware decoder pipeline
    _player.stop();
    if (mounted && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _osdHideTimer?.cancel();
    _progressSaveTimer?.cancel();
    _seekCommitTimer?.cancel();
    _playbackWatchdogTimer?.cancel();
    _resumeSafetyTimer?.cancel();
    _errorDebounceTimer?.cancel();

    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _drawerSseSubscription?.cancel();
    _drawerOrchestrator?.cancel();

    if (!_isExiting) {
      _saveProgress();
      _player.stop().catchError((_) {});
    }
    _player.dispose().catchError((_) {});

    _backButtonFocus.dispose();
    _streamsNotifier.dispose();
    _mainFocusNode.dispose();
    _playPauseButtonFocus.dispose();
    _subtitlesButtonFocus.dispose();
    _audioTrackButtonFocus.dispose();
    _sourceSwitcherButtonFocus.dispose();
    _episodesButtonFocus.dispose();
    _hudController.dispose();

    _positionNotifier.dispose();
    _durationNotifier.dispose();
    _bufferNotifier.dispose();

    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackAction();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _mainFocusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Hardware-accelerated Video Surface
              Video(
                key: ValueKey(_videoController),
                controller: _videoController,
                controls: NoVideoControls,
                subtitleViewConfiguration: SubtitleViewConfiguration(
                  style: TextStyle(
                    height: 1.35,
                    fontSize: _subtitleFontSize,
                    letterSpacing: 0.2,
                    wordSpacing: 0.5,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    shadows: const [
                      Shadow(offset: Offset(-1.5, -1.5), color: Colors.black),
                      Shadow(offset: Offset(1.5, -1.5), color: Colors.black),
                      Shadow(offset: Offset(1.5, 1.5), color: Colors.black),
                      Shadow(offset: Offset(-1.5, 1.5), color: Colors.black),
                    ],
                  ),
                ),
              ),

              // Buffering indicator
              if (_isBuffering && !_showOsd && _errorMessage == null)
                const Center(
                  child: CircularProgressIndicator(color: TVTheme.primary, strokeWidth: 3),
                ),

              // Error display
              if (_errorMessage != null)
                Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 520),
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: TVTheme.primary),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 15),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TvFocusButton(
                              label: 'Switch Source',
                              icon: Icons.tune_rounded,
                              autofocus: true,
                              onPressed: _showSourcesDialog,
                            ),
                            const SizedBox(width: 14),
                            TvFocusButton(
                              label: 'Back',
                              icon: Icons.arrow_back_rounded,
                              isPrimary: false,
                              onPressed: _exitPlayer,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              // Quick TV OSD Action HUD
              PlayerHud(controller: _hudController),

              // Interactive TV OSD Layer
              if (_showOsd) _buildOsdOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOsdOverlay() {
    return GestureDetector(
      onTap: _resetOsdTimer,
      child: Container(
        color: Colors.black.withValues(alpha: 0.65),
        padding: const EdgeInsets.symmetric(
          horizontal: TVTheme.overscanMargin,
          vertical: 32,
        ),
        child: Column(
          children: [
            // Top Title Bar
            Row(
              children: [
                IconButton(
                  focusNode: _backButtonFocus,
                  onPressed: _exitPlayer,
                  icon: const Icon(Icons.arrow_back, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.movieTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$_currentProvider • $_currentQuality${widget.mediaType == 'tv' && _currentSeason != null ? " • S${_currentSeason}E${_currentEpisode ?? 1}" : ""}',
                        style: const TextStyle(fontSize: 13, color: TVTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Spacer(),

            // Center Seek / Position Bar (Uses ValueListenableBuilder - Zero Parent Rebuilds)
            ValueListenableBuilder<Duration>(
              valueListenable: _positionNotifier,
              builder: (ctx, pos, _) {
                final dur = _durationNotifier.value;
                final posSeconds = pos.inSeconds;
                final durSeconds = dur.inSeconds;
                final progress = durSeconds > 0 ? (posSeconds / durSeconds).clamp(0.0, 1.0) : 0.0;

                return Column(
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        activeTrackColor: TVTheme.primary,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: progress,
                        onChanged: (val) {
                          _resetOsdTimer();
                          final newSec = (val * durSeconds).toInt();
                          _player.seek(Duration(seconds: newSec));
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDuration(posSeconds),
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                          Text(
                            _formatDuration(durSeconds),
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            // Bottom TV Action Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildOsdIconButton(
                  focusNode: _playPauseButtonFocus,
                  icon: _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  label: _isPlaying ? 'Pause' : 'Play',
                  nextFocus: _subtitlesButtonFocus,
                  onPressed: () {
                    _resetOsdTimer();
                    final wasPlaying = _player.state.playing;
                    _player.playOrPause();
                    if (wasPlaying) {
                      _hudController.triggerPause();
                    } else {
                      _hudController.triggerPlay();
                    }
                  },
                ),
                const SizedBox(width: 24),
                _buildOsdIconButton(
                  focusNode: _subtitlesButtonFocus,
                  icon: Icons.subtitles_rounded,
                  label: 'Subtitles',
                  prevFocus: _playPauseButtonFocus,
                  nextFocus: _audioTrackButtonFocus,
                  onPressed: () {
                    _resetOsdTimer();
                    _showSubtitleDialog();
                  },
                ),
                const SizedBox(width: 24),
                _buildOsdIconButton(
                  focusNode: _audioTrackButtonFocus,
                  icon: Icons.audiotrack_rounded,
                  label: 'Audio',
                  prevFocus: _subtitlesButtonFocus,
                  nextFocus: _sourceSwitcherButtonFocus,
                  onPressed: () {
                    _resetOsdTimer();
                    _showAudioDialog();
                  },
                ),
                const SizedBox(width: 24),
                _buildOsdIconButton(
                  focusNode: _sourceSwitcherButtonFocus,
                  icon: Icons.tune_rounded,
                  label: 'Sources',
                  prevFocus: _audioTrackButtonFocus,
                  nextFocus: widget.mediaType == 'tv' ? _episodesButtonFocus : null,
                  onPressed: () {
                    _resetOsdTimer();
                    _showSourcesDialog();
                  },
                ),
                if (widget.mediaType == 'tv') ...[
                  const SizedBox(width: 24),
                  _buildOsdIconButton(
                    focusNode: _episodesButtonFocus,
                    icon: Icons.video_library_rounded,
                    label: 'Episodes',
                    prevFocus: _sourceSwitcherButtonFocus,
                    onPressed: () {
                      _resetOsdTimer();
                      _showEpisodesDialog();
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildOsdIconButton({
    required FocusNode focusNode,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    FocusNode? nextFocus,
    FocusNode? prevFocus,
  }) {
    return Focus(
      focusNode: focusNode,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            _resetOsdTimer();
            nextFocus?.requestFocus();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _resetOsdTimer();
            prevFocus?.requestFocus();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowDown || event.logicalKey == LogicalKeyboardKey.arrowUp) {
            _resetOsdTimer();
            return KeyEventResult.handled;
          }
        }
        return TvShortcuts.handleKeyEvent(event, onActivate: onPressed);
      },
      child: Builder(
        builder: (ctx) {
          final isFocused = Focus.of(ctx).hasFocus;
          return GestureDetector(
            onTap: onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: isFocused ? Colors.white : Colors.white12,
                borderRadius: BorderRadius.circular(8),
                boxShadow: isFocused ? TVTheme.focusShadows : [],
              ),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: isFocused ? Colors.black : Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      color: isFocused ? Colors.black : Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
