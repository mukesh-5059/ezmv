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
  final List<SeasonSummary>? seasons;
  final String? overview;
  final String? releaseDate;
  final double? ratingScore;
  final int? voteCount;
  final List<String>? genres;
  final String? originalLanguage;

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
  String? _errorMessage;

  List<StreamSource> _availableStreams = [];
  late String _currentStreamUrl;
  late String _currentQuality;
  late String _currentProvider;
  Map<String, String>? _currentHeaders;
  bool _isSwitchingStream = false;

  List<SubtitleTrackInfo> _subtitles = [];
  SubtitleTrackInfo? _selectedSubtitle;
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
    _availableStreams = widget.availableStreams ?? [];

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
  }

  void _configureHardwareAndBuffer(Player? p) {
    try {
      final platform = (p?.platform as dynamic);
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
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
      ),
    );
    _configureHardwareAndBuffer(_player);

    _videoController = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );

    _attachPlayerListeners();
    _openCurrentStream();
    _loadInitialSubtitleSettings();
    _loadSubtitlesAsync();
    _progressSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
  }

  void _attachPlayerListeners() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();

    Timer? errorDebounceTimer;
    _subscriptions.add(_player.stream.error.listen((error) {
      if (!mounted || error.isEmpty) return;
      errorDebounceTimer?.cancel();
      errorDebounceTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted && !_player.state.playing && _player.state.buffering) {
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

      if (mounted) {
        setState(() {
          final externalTracks = _subtitles.where((s) => s.isExternal).toList();
          _subtitles = [...embedded, ...externalTracks];
        });
      }
    }));

    _subscriptions.add(_player.stream.duration.listen((dur) {
      if (dur > Duration.zero && _pendingResumePosition != null && !_isResumeSeekDispatched) {
        _checkAndTriggerResumeSeek(dur);
      }
    }));

    _subscriptions.add(_player.stream.position.listen((pos) {
      if (_pendingResumePosition != null && !_isResumeSeekDispatched) {
        final dur = _player.state.duration;
        if (dur > Duration.zero) {
          _checkAndTriggerResumeSeek(dur);
        }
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
        if (currentDur > Duration.zero) {
          _checkAndTriggerResumeSeek(currentDur);
        }
      }
    });
  }

  Future<void> _openCurrentStream() async {
    try {
      final start = _pendingResumePosition;
      await _player.open(
        Media(
          _currentStreamUrl,
          httpHeaders: _requestHeaders,
          start: start,
        ),
        play: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString());
      }
    }
  }

  Future<void> _switchStream(StreamSource newStream) async {
    if (_isSwitchingStream) return;
    _isSwitchingStream = true;

    final currentPos = _player.state.position;
    final resumeTarget = currentPos > Duration.zero ? currentPos : _pendingResumePosition;

    try {
      _saveProgress();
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
        configuration: const PlayerConfiguration(
          bufferSize: 32 * 1024 * 1024,
        ),
      );
      _configureHardwareAndBuffer(newPlayer);

      final newController = VideoController(
        newPlayer,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
        ),
      );

      setState(() {
        _player = newPlayer;
        _videoController = newController;
        _currentStreamUrl = newStream.url;
        _currentQuality = newStream.quality;
        _currentProvider = newStream.provider;
        _currentHeaders = newStream.headers;
        _errorMessage = null;
      });

      _attachPlayerListeners();

      await newPlayer.open(
        Media(
          newStream.url,
          httpHeaders: _requestHeaders,
          start: resumeTarget,
        ),
        play: true,
      );
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Switch stream error: $e');
    } finally {
      _isSwitchingStream = false;
    }
  }

  Future<void> _loadInitialSubtitleSettings() async {
    final savedFontSize = await StorageService.instance.getSubtitleFontSize(defaultSize: 24.0);
    final savedDelay = await StorageService.instance.getSubtitleDelay(
      widget.imdbId,
      mediaType: widget.mediaType,
      season: widget.season,
      episode: widget.episode,
    );
    if (mounted) {
      setState(() {
        _subtitleFontSize = savedFontSize.clamp(16.0, 36.0);
        _subtitleDelaySeconds = savedDelay;
      });
      if (savedDelay != 0.0) {
        try {
          (_player.platform as dynamic)?.setProperty('sub-delay', savedDelay.toStringAsFixed(3));
        } catch (_) {}
      }
    }
  }

  Future<void> _loadSubtitlesAsync() async {
    if (!mounted) return;
    setState(() => _isLoadingSubtitles = true);
    try {
      final tracks = await ApiClient.instance.getSubtitles(
        widget.mediaType,
        widget.imdbId,
        season: widget.season,
        episode: widget.episode,
      );
      if (!mounted) return;

      SubtitleTrackInfo? trackToSelect;
      final eng = tracks.where((t) => t.isEnglish).toList();
      if (eng.isNotEmpty) {
        trackToSelect = eng.first;
      }

      setState(() {
        final embedded = _subtitles.where((s) => !s.isExternal).toList();
        _subtitles = [...embedded, ...tracks];
        _isLoadingSubtitles = false;
      });

      if (trackToSelect != null) {
        _applySubtitleTrack(trackToSelect);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingSubtitles = false);
    }
  }

  Future<void> _applySubtitleTrack(SubtitleTrackInfo track) async {
    setState(() => _selectedSubtitle = track);
    if (track.isExternal && track.url.isNotEmpty) {
      await _player.setSubtitleTrack(SubtitleTrack.uri(track.url, title: track.name, language: track.language));
    } else if (track.id != null) {
      await _player.setSubtitleTrack(SubtitleTrack(track.id!, track.name, track.language));
    }
  }

  Future<void> _disableSubtitles() async {
    setState(() => _selectedSubtitle = null);
    await _player.setSubtitleTrack(SubtitleTrack.no());
  }

  void _saveProgress() {
    final pos = _player.state.position;
    final dur = _player.state.duration;
    if (dur.inSeconds > 30) {
      final entry = ContinueWatchingEntry(
        imdbId: widget.imdbId,
        tmdbId: widget.tmdbId,
        title: widget.movieTitle,
        posterPath: widget.posterPath,
        backdropPath: widget.backdropPath,
        mediaType: widget.mediaType,
        season: widget.season,
        episode: widget.episode,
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
      if (progressRatio >= 0.92) {
        StorageService.instance.markCompleted(entry);
      }

      if (progressRatio >= 0.98 || (dur.inSeconds - pos.inSeconds) <= 30) {
        StorageService.instance.removeContinueWatching(widget.imdbId, tmdbId: widget.tmdbId);
      } else if (pos.inSeconds > 15) {
        StorageService.instance.saveContinueWatching(entry);
      }
    }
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
          season: widget.season,
          episode: widget.episode,
        );
        try {
          (_player.platform as dynamic)?.setProperty('sub-delay', delay.toStringAsFixed(3));
        } catch (_) {}
      },
    );

    if (result != null) {
      if (result.isOff) {
        _disableSubtitles();
      } else if (result.track != null) {
        _applySubtitleTrack(result.track!);
      }
    }
  }

  Future<void> _openAudioTrackPicker() async {
    final audioTracks = _player.state.tracks.audio;
    if (audioTracks.isEmpty) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: MobileTheme.surfaceElevated,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Audio Tracks', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              const Divider(color: Colors.white12, height: 20),
              ...audioTracks.map((t) {
                final isSelected = _player.state.track.audio.id == t.id;
                final label = t.title?.isNotEmpty == true
                    ? t.title!
                    : (t.language?.isNotEmpty == true ? t.language!.toUpperCase() : 'Track ${t.id}');
                return ListTile(
                  title: Text(label, style: TextStyle(color: isSelected ? MobileTheme.accent : Colors.white)),
                  trailing: isSelected ? const Icon(Icons.check, color: MobileTheme.accent) : null,
                  onTap: () {
                    _player.setAudioTrack(t);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openSourcePicker() async {
    final selected = await StreamSelectorBottomSheet.show(
      context: context,
      movie: MovieSummary(
        imdbId: widget.imdbId,
        tmdbId: widget.tmdbId,
        title: widget.movieTitle,
        overview: widget.overview ?? '',
        releaseDate: widget.releaseDate ?? '',
        posterPath: widget.posterPath ?? '',
        backdropPath: widget.backdropPath ?? '',
        ratingScore: widget.ratingScore ?? 0.0,
        voteCount: widget.voteCount ?? 0,
        mediaType: widget.mediaType,
        genres: (widget.genres ?? []).map((g) => Genre(slug: g.toLowerCase(), name: g)).toList(),
        originalLanguage: widget.originalLanguage,
      ),
      mediaType: widget.mediaType,
      season: widget.season,
      episode: widget.episode,
      initialStreams: _availableStreams.isNotEmpty ? _availableStreams : null,
    );

    if (selected != null && mounted) {
      _switchStream(selected);
    }
  }

  @override
  void dispose() {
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
    return Scaffold(
      backgroundColor: Colors.black,
      body: MaterialVideoControlsTheme(
        normal: MaterialVideoControlsThemeData(
          volumeGesture: true,
          brightnessGesture: true,
          seekGesture: true,
          seekOnDoubleTap: true,
          topButtonBar: [
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.movieTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (_currentQuality.isNotEmpty)
              InkWell(
                onTap: _openSourcePicker,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: MobileTheme.accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: MobileTheme.accent, width: 0.8),
                  ),
                  child: Text(
                    _currentProvider.isNotEmpty ? '$_currentQuality • $_currentProvider' : _currentQuality,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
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
          ],
        ),
        fullscreen: const MaterialVideoControlsThemeData(
          volumeGesture: true,
          brightnessGesture: true,
          seekGesture: true,
          seekOnDoubleTap: true,
        ),
        child: Stack(
          children: [
            GestureDetector(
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
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_errorMessage != null)
              Center(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  margin: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: MobileTheme.accent),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline_rounded, color: MobileTheme.accent, size: 40),
                      const SizedBox(height: 12),
                      const Text(
                        'Playback Error',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
                        child: const Text('Go Back'),
                      ),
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
