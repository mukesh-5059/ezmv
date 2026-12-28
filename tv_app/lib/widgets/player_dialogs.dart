import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import 'stream_selector.dart';
import 'tv_focus_button.dart';
import 'tv_shortcuts.dart';

Future<T?> showSidePanelDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required String barrierLabel,
  double width = 420.0,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, anim1, anim2) {
      return Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: (MediaQuery.of(ctx).size.width * 0.44).clamp(360.0, width),
          height: double.infinity,
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                bottomLeft: Radius.circular(16),
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xF707080B),
                  border: Border(
                    left: BorderSide(color: Color(0x33FFFFFF), width: 1.5),
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
                    child: builder(ctx),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, anim1, anim2, child) {
      final curve = CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic);
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1.0, 0.0),
          end: Offset.zero,
        ).animate(curve),
        child: child,
      );
    },
  );
}

class AudioPickerDialog extends StatelessWidget {
  final List<AudioTrack> tracks;
  final AudioTrack selectedTrack;

  const AudioPickerDialog({
    super.key,
    required this.tracks,
    required this.selectedTrack,
  });

  static Future<AudioTrack?> show({
    required BuildContext context,
    required List<AudioTrack> tracks,
    required AudioTrack selectedTrack,
  }) {
    return showSidePanelDialog<AudioTrack>(
      context: context,
      barrierLabel: 'Dismiss Audio',
      builder: (ctx) => AudioPickerDialog(
        tracks: tracks,
        selectedTrack: selectedTrack,
      ),
    );
  }

  static String formatAudioTrackLabel(AudioTrack t) {
    final lang = t.language ?? '';
    final title = t.title ?? '';
    final id = t.id;
    if (title.isNotEmpty && lang.isNotEmpty) return '$title ($lang)';
    if (title.isNotEmpty) return title;
    if (lang.isNotEmpty) return lang.toUpperCase();
    return 'Track #$id';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.audiotrack_rounded, color: TVTheme.primary, size: 24),
            const SizedBox(width: 12),
            const Text(
              'Audio Tracks',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white70),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Divider(height: 1, color: Colors.white12),
        const SizedBox(height: 12),
        Expanded(
          child: tracks.isEmpty
              ? const Center(
                  child: Text(
                    'No alternative audio tracks available',
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                )
              : ListView.separated(
                  itemCount: tracks.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, idx) {
                    final t = tracks[idx];
                    final isSelected = selectedTrack.id == t.id;
                    return _DialogTile(
                      label: formatAudioTrackLabel(t),
                      isSelected: isSelected,
                      autofocus: isSelected || (idx == 0 && (selectedTrack.id == 'no' || selectedTrack.id == 'auto')),
                      isFirst: idx == 0,
                      isLast: idx == tracks.length - 1,
                      onSelected: () => Navigator.of(context).pop(t),
                    );
                  },
                ),
        ),
        const SizedBox(height: 12),
        const Center(
          child: Text(
            'Press Back to close',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class SourcesPickerDialog extends StatefulWidget {
  final List<StreamSource> streams;
  final ValueListenable<List<StreamSource>>? streamsListenable;
  final String currentStreamUrl;
  final String mediaType;
  final String imdbId;
  final int? tmdbId;
  final String? title;
  final int? season;
  final int? episode;
  final TvSeason? seasonData;
  final TvEpisode? episodeData;
  final int? year;
  final List<String>? genres;
  final String? originalLanguage;
  final String? defaultLanguage;
  final int? runtimeMinutes;
  final Set<String> failedStreamUrls;
  final ValueChanged<List<StreamSource>>? onStreamsDiscovered;
  final bool autoSwitchEnabled;
  final ValueChanged<bool>? onAutoSwitchChanged;

  const SourcesPickerDialog({
    super.key,
    required this.streams,
    this.streamsListenable,
    required this.currentStreamUrl,
    required this.mediaType,
    required this.imdbId,
    this.tmdbId,
    this.title,
    this.season,
    this.episode,
    this.seasonData,
    this.episodeData,
    this.year,
    this.genres,
    this.originalLanguage,
    this.defaultLanguage,
    this.runtimeMinutes,
    this.failedStreamUrls = const {},
    this.onStreamsDiscovered,
    this.autoSwitchEnabled = true,
    this.onAutoSwitchChanged,
  });

  static Future<StreamSource?> show({
    required BuildContext context,
    required List<StreamSource> streams,
    ValueListenable<List<StreamSource>>? streamsListenable,
    required String currentStreamUrl,
    required String mediaType,
    required String imdbId,
    int? tmdbId,
    String? title,
    int? season,
    int? episode,
    TvSeason? seasonData,
    TvEpisode? episodeData,
    int? year,
    List<String>? genres,
    String? originalLanguage,
    String? defaultLanguage,
    int? runtimeMinutes,
    Set<String> failedStreamUrls = const {},
    ValueChanged<List<StreamSource>>? onStreamsDiscovered,
    bool autoSwitchEnabled = true,
    ValueChanged<bool>? onAutoSwitchChanged,
  }) {
    return showSidePanelDialog<StreamSource>(
      context: context,
      barrierLabel: 'Dismiss Sources',
      width: 480,
      builder: (ctx) => SourcesPickerDialog(
        streams: streams,
        streamsListenable: streamsListenable,
        currentStreamUrl: currentStreamUrl,
        mediaType: mediaType,
        imdbId: imdbId,
        tmdbId: tmdbId,
        title: title,
        season: season,
        episode: episode,
        seasonData: seasonData,
        episodeData: episodeData,
        year: year,
        genres: genres,
        originalLanguage: originalLanguage,
        defaultLanguage: defaultLanguage,
        runtimeMinutes: runtimeMinutes,
        failedStreamUrls: failedStreamUrls,
        onStreamsDiscovered: onStreamsDiscovered,
        autoSwitchEnabled: autoSwitchEnabled,
        onAutoSwitchChanged: onAutoSwitchChanged,
      ),
    );
  }

  @override
  State<SourcesPickerDialog> createState() => _SourcesPickerDialogState();
}

class _SourceFilterOption {
  final String key;
  final String label;
  final int count;
  const _SourceFilterOption({required this.key, required this.label, required this.count});
}

class _SourcesPickerDialogState extends State<SourcesPickerDialog> {
  late List<StreamSource> _availableStreams;
  late bool _autoSwitchEnabled;
  int _currentBatch = 1;
  int _totalBatches = 1;

  bool _isScraping = false;
  bool _isScrapingMore = false;
  bool _isBackendFallback = false;
  String? _backendFallbackReason;
  String? _scrapeError;
  String _scrapeStatusMessage = 'Connecting to scrapers...';
  int _scrapeStage = 0;
  int _stage1Current = 0;
  int _stage1Total = 0;
  int _stage1Healthy = 0;
  int _stage2Current = 0;
  int _stage2Total = 0;
  int _stage2Qualified = 0;
  final Map<String, ({StreamProgressStatus status, int count})> _providerStatuses = {};
  SourceOrchestrator? _orchestrator;
  MediaScrapeTarget? _target;
  bool _lastScrapeWasNextBatch = false;
  bool _didInitialAutoFocus = false;

  bool _filtersOpen = false;
  final Set<String> _selectedQualities = {};
  final Set<String> _selectedLanguages = {};
  final Set<String> _selectedSources = {};

  final FocusNode _rescrapeFocusNode = FocusNode();
  final FocusNode _closeFocusNode = FocusNode();
  final FocusNode _autoSwitchFocusNode = FocusNode();
  final FocusNode _nextBatchFocusNode = FocusNode();
  final FocusNode _filterFocusNode = FocusNode();
  final FocusNode _firstStreamFocusNode = FocusNode();
  final FocusNode _emptyResetFocusNode = FocusNode();
  final FocusNode _filterResetFocusNode = FocusNode();
  final FocusNode _firstFilterChipFocusNode = FocusNode();
  final FocusNode _filterShowFocusNode = FocusNode();
  final FocusNode _scrapeCancelFocusNode = FocusNode();
  final FocusNode _scrapeRetryFocusNode = FocusNode();
  final FocusScopeNode _filterPanelScopeNode = FocusScopeNode();
  final ScrollController _streamsScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _availableStreams = List.of(widget.streamsListenable?.value ?? widget.streams);
    widget.streamsListenable?.addListener(_onExternalStreamsChanged);
    _autoSwitchEnabled = widget.autoSwitchEnabled;

    _currentBatch = _availableStreams
        .map((s) => s.batchNumber ?? 1)
        .fold<int>(1, (prev, elem) => elem > prev ? elem : prev);

    if (_availableStreams.isEmpty && widget.imdbId.isNotEmpty) {
      _startScrape(rescrape: true);
    } else {
      _initOrchestrator();
    }
  }

  @override
  void dispose() {
    widget.streamsListenable?.removeListener(_onExternalStreamsChanged);
    _orchestrator?.cancel();
    _rescrapeFocusNode.dispose();
    _closeFocusNode.dispose();
    _autoSwitchFocusNode.dispose();
    _nextBatchFocusNode.dispose();
    _filterFocusNode.dispose();
    _firstStreamFocusNode.dispose();
    _emptyResetFocusNode.dispose();
    _filterResetFocusNode.dispose();
    _firstFilterChipFocusNode.dispose();
    _filterShowFocusNode.dispose();
    _scrapeCancelFocusNode.dispose();
    _scrapeRetryFocusNode.dispose();
    _filterPanelScopeNode.dispose();
    _streamsScrollController.dispose();
    super.dispose();
  }

  void _onExternalStreamsChanged() {
    if (!mounted || _isScraping) return;
    final incoming = widget.streamsListenable?.value;
    if (incoming == null) return;
    setState(() {
      _availableStreams = List.of(incoming);
      _pruneStaleFilters();
    });
  }

  Future<MediaScrapeTarget> _resolveTarget() async {
    return _target ??= await MediaScrapeTarget.resolve(
      imdbId: widget.imdbId,
      tmdbId: widget.tmdbId,
      title: widget.title ?? widget.imdbId,
      mediaType: widget.mediaType,
      season: widget.season,
      episode: widget.episode,
      year: widget.year,
      genres: widget.genres ?? const [],
      originalLanguage: widget.originalLanguage,
      defaultLanguage: widget.defaultLanguage,
      seasonData: widget.seasonData,
      episodeData: widget.episodeData,
    );
  }

  void _initOrchestrator() async {
    final orch = await SourceOrchestrator.createRemoteOrchestrator();
    final target = await _resolveTarget();
    if (!mounted) return;
    _orchestrator ??= orch;
    final plans = orch.planBatches(target);
    if (mounted) {
      setState(() => _totalBatches = plans.isEmpty ? 1 : plans.length);
    }
  }

  void _resetScrapeTelemetry(String initialMsg, {required bool isMore}) {
    _isScraping = true;
    _isScrapingMore = isMore;
    _isBackendFallback = false;
    _backendFallbackReason = null;
    _scrapeError = null;
    _scrapeStage = 0;
    _stage1Current = 0;
    _stage1Total = 0;
    _stage1Healthy = 0;
    _stage2Current = 0;
    _stage2Total = 0;
    _stage2Qualified = 0;
    _providerStatuses.clear();
    _scrapeStatusMessage = initialMsg;
    _filtersOpen = false;
  }

  void _handleStageEvent(ProbingStageEvent event) {
    if (!mounted) return;
    setState(() {
      _scrapeStage = event.stage;
      if (event.stage == 1) {
        _stage1Current = event.current;
        _stage1Total = event.total;
        _stage1Healthy = event.healthy;
      } else if (event.stage == 2) {
        _stage2Current = event.current;
        _stage2Total = event.total;
        _stage2Qualified = event.qualified;
      }
    });
  }

  void _startScrape({bool rescrape = false}) async {
    if (_isScraping) return;
    _orchestrator?.cancel();
    _lastScrapeWasNextBatch = false;

    setState(() {
      if (rescrape) _currentBatch = 1;
      _resetScrapeTelemetry(
        'Searching Batch 1 scrapers for ${widget.title ?? widget.imdbId}...',
        isMore: false,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isScraping) _scrapeCancelFocusNode.requestFocus();
    });

    try {
      final orch = await SourceOrchestrator.createRemoteOrchestrator();
      if (!mounted) {
        orch.cancel();
        return;
      }
      _orchestrator = orch;
      final target = await _resolveTarget();
      final plans = orch.planBatches(target);
      final totalBatches = plans.isEmpty ? 1 : plans.length;

      final streams = await orch.scrapeWithBackendFallback(
        target: target,
        onProgress: (msg) {
          if (mounted) setState(() => _scrapeStatusMessage = msg);
        },
        onStageProgress: _handleStageEvent,
        onProviderStatus: (provider, status, count) {
          if (mounted) setState(() => _providerStatuses[provider] = (status: status, count: count));
        },
        onBackendFallback: (reason) {
          if (mounted) {
            setState(() {
              _isBackendFallback = true;
              _backendFallbackReason = reason;
            });
          }
        },
      );
      if (!mounted || orch.isCancelled) return;

      if (streams.isEmpty) {
        setState(() {
          _isScraping = false;
          _totalBatches = totalBatches;
          _scrapeError = 'No playable streams found for this title.';
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrapeRetryFocusNode.requestFocus();
        });
        return;
      }

      setState(() {
        _availableStreams = streams;
        _currentBatch = streams.map((s) => s.batchNumber ?? 1).fold<int>(1, (a, b) => b > a ? b : a);
        _totalBatches = totalBatches;
        _isScraping = false;
        _scrapeError = null;
        _pruneStaleFilters();
      });
      widget.onStreamsDiscovered?.call(streams);
      _focusListEntryPostFrame();
    } catch (err) {
      if (!mounted) return;
      final isOnline = await StreamRanker.checkInternetReachability();
      if (!mounted) return;
      setState(() {
        _isScraping = false;
        _scrapeError = !isOnline
            ? 'Network error: Check Wi-Fi or Ethernet connection.'
            : 'Scrapers temporarily unavailable ($err).';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrapeRetryFocusNode.requestFocus();
      });
    }
  }

  void _scrapeNextBatch() async {
    if (_isScraping || _currentBatch >= _totalBatches) return;
    _orchestrator?.cancel();
    _lastScrapeWasNextBatch = true;
    final nextBatch = _currentBatch + 1;

    setState(() {
      _resetScrapeTelemetry(
        'Searching Batch $nextBatch of $_totalBatches scrapers...',
        isMore: true,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isScraping) _scrapeCancelFocusNode.requestFocus();
    });

    try {
      final orch = await SourceOrchestrator.createRemoteOrchestrator();
      if (!mounted) {
        orch.cancel();
        return;
      }
      _orchestrator = orch;
      final target = await _resolveTarget();
      final res = await orch.scrapeBatch(
        target: target,
        batchNumber: nextBatch,
        onProgress: (msg) {
          if (mounted) setState(() => _scrapeStatusMessage = msg);
        },
        onStageProgress: _handleStageEvent,
        onProviderStatus: (provider, status, count) {
          if (mounted) setState(() => _providerStatuses[provider] = (status: status, count: count));
        },
      );
      if (!mounted || orch.isCancelled) return;

      final existingUrls = _availableStreams.map((s) => s.url).toSet();
      final uniqueNew = res.streams.where((s) => !existingUrls.contains(s.url)).toList();
      final combined = [..._availableStreams, ...uniqueNew]..sort(StreamRanker.compareBySpeed);

      setState(() {
        _availableStreams = combined;
        _currentBatch = nextBatch;
        _totalBatches = res.totalBatches > 0 ? res.totalBatches : _totalBatches;
        _isScraping = false;
        _isScrapingMore = false;
        _scrapeError = null;
        _pruneStaleFilters();
      });
      if (uniqueNew.isNotEmpty) widget.onStreamsDiscovered?.call(combined);
      _focusListEntryPostFrame();
    } catch (err) {
      if (!mounted) return;
      final isOnline = await StreamRanker.checkInternetReachability();
      if (!mounted) return;
      setState(() {
        _isScraping = false;
        _isScrapingMore = false;
        _scrapeError = !isOnline
            ? 'Network error: Check Wi-Fi or Ethernet connection.'
            : 'Failed to scrape Batch $nextBatch ($err).';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrapeRetryFocusNode.requestFocus();
      });
    }
  }

  void _cancelScrape() {
    _orchestrator?.cancel();
    if (_availableStreams.isEmpty) {
      Navigator.of(context).pop(null);
      return;
    }
    setState(() {
      _isScraping = false;
      _isScrapingMore = false;
      _scrapeError = null;
    });
    _focusListEntryPostFrame();
  }

  void _focusListEntryPostFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_filtersOpen) {
        if (_firstFilterChipFocusNode.context != null) {
          _firstFilterChipFocusNode.requestFocus();
        } else if (_filterResetFocusNode.context != null) {
          _filterResetFocusNode.requestFocus();
        } else if (_filterShowFocusNode.context != null) {
          _filterShowFocusNode.requestFocus();
        }
        return;
      }
      if (_filteredStreams.isEmpty) {
        if (_emptyResetFocusNode.context != null) {
          _emptyResetFocusNode.requestFocus();
        } else {
          _filterFocusNode.requestFocus();
        }
        return;
      }
      if (_firstStreamFocusNode.context != null) {
        _firstStreamFocusNode.requestFocus();
      } else {
        _autoSwitchFocusNode.requestFocus();
      }
    });
  }

  bool get _hasMoreBatches => _currentBatch < _totalBatches || _isScrapingMore;
  bool get _scrapeUiVisible => _isScraping || _scrapeError != null;

  int get _activeFilterAxes =>
      (_selectedQualities.isNotEmpty ? 1 : 0) +
      (_selectedLanguages.isNotEmpty ? 1 : 0) +
      (_selectedSources.isNotEmpty ? 1 : 0);

  void _pruneStaleFilters() {
    final qualities = _availableStreams.map((s) => s.quality).toSet();
    final languages = _availableStreams.expand((s) => s.languages.map((l) => l.trim().toLowerCase())).toSet();
    final sources = _availableStreams.map((s) => s.provider.trim().toLowerCase()).toSet();
    _selectedQualities.removeWhere((q) => !qualities.contains(q));
    _selectedLanguages.removeWhere((l) => !languages.contains(l));
    _selectedSources.removeWhere((p) => !sources.contains(p));
  }

  void _resetFilters() {
    setState(() {
      _selectedQualities.clear();
      _selectedLanguages.clear();
      _selectedSources.clear();
    });
  }

  void _toggleFilterKey(Set<String> target, String? key) {
    setState(() {
      if (key == null) {
        target.clear();
      } else if (!target.remove(key)) {
        target.add(key);
      }
    });
  }

  static int _qualitySortWeight(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('2160') || q.contains('4k') || q.contains('uhd')) return 4;
    if (q.contains('1080') || q.contains('fhd')) return 3;
    if (q.contains('720') || q.contains('hd')) return 2;
    if (q.contains('480') || q.contains('sd')) return 1;
    return 0;
  }

  static String _formatLangLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return raw;
    const map = <String, String>{
      'en': 'English',
      'eng': 'English',
      'ja': 'Japanese',
      'jpn': 'Japanese',
      'ta': 'Tamil',
      'tam': 'Tamil',
      'hi': 'Hindi',
      'hin': 'Hindi',
      'te': 'Telugu',
      'tel': 'Telugu',
      'ml': 'Malayalam',
      'mal': 'Malayalam',
      'kn': 'Kannada',
      'kan': 'Kannada',
      'ko': 'Korean',
      'kor': 'Korean',
      'zh': 'Chinese',
      'zho': 'Chinese',
      'es': 'Spanish',
      'spa': 'Spanish',
      'fr': 'French',
      'fra': 'French',
      'de': 'German',
      'deu': 'German',
      'multi': 'Multi',
      'dual': 'Dual Audio',
    };
    final lower = trimmed.toLowerCase();
    if (map.containsKey(lower)) return map[lower]!;
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }

  List<_SourceFilterOption> _collectOptions(
    Iterable<String> Function(StreamSource s) extractor, {
    required bool normalizeLowerKey,
    String Function(String raw)? labelBuilder,
    int Function(String a, String b)? customSort,
  }) {
    final counts = <String, int>{};
    final labels = <String, String>{};
    for (final s in _availableStreams) {
      final seenInStream = <String>{};
      for (final raw in extractor(s)) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) continue;
        final key = normalizeLowerKey ? trimmed.toLowerCase() : trimmed;
        if (!seenInStream.add(key)) continue;
        counts[key] = (counts[key] ?? 0) + 1;
        labels.putIfAbsent(key, () => labelBuilder != null ? labelBuilder(trimmed) : trimmed);
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        if (customSort != null) return customSort(a, b);
        final cmp = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
        return cmp != 0 ? cmp : (labels[a] ?? a).compareTo(labels[b] ?? b);
      });
    return keys.map((k) => _SourceFilterOption(key: k, label: labels[k] ?? k, count: counts[k] ?? 0)).toList();
  }

  Color _qualityColor(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('4k') || q.contains('2160') || q.contains('uhd')) return const Color(0xFFF59E0B);
    if (q.contains('1080') || q.contains('fhd')) return const Color(0xFF3B82F6);
    if (q.contains('720') || q.contains('hd')) return const Color(0xFF10B981);
    return TVTheme.textSecondary;
  }

  bool _isStreamFailed(StreamSource s) => s.isFailed || widget.failedStreamUrls.contains(s.url);

  bool _matchesFilters(StreamSource s) {
    if (_selectedQualities.isNotEmpty && !_selectedQualities.contains(s.quality)) return false;
    if (_selectedLanguages.isNotEmpty &&
        !s.languages.any((l) => _selectedLanguages.contains(l.trim().toLowerCase()))) {
      return false;
    }
    if (_selectedSources.isNotEmpty && !_selectedSources.contains(s.provider.trim().toLowerCase())) {
      return false;
    }
    return true;
  }

  List<StreamSource> get _filteredStreams {
    final base = _availableStreams.where(_matchesFilters).toList();
    final active = base.where((s) => !_isStreamFailed(s)).toList()
      ..sort(StreamRanker.compareBySpeed);
    final failed = base.where(_isStreamFailed).toList();
    return [...active, ...failed];
  }

  Widget _buildFilterPanel(
    List<_SourceFilterOption> qualityOpts,
    List<_SourceFilterOption> languageOpts,
    List<_SourceFilterOption> sourceOpts,
    int matchedCount,
  ) {
    bool assignedFirstChip = false;
    FocusNode? takeFirstChipNode() {
      if (assignedFirstChip) return null;
      assignedFirstChip = true;
      return _firstFilterChipFocusNode;
    }

    Widget buildSection(String heading, List<_SourceFilterOption> options, Set<String> selectedKeys) {
      if (options.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              heading.toUpperCase(),
              style: const TextStyle(
                color: TVTheme.textMuted,
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TvFilterChip(
                  focusNode: takeFirstChipNode(),
                  label: 'All',
                  active: selectedKeys.isEmpty,
                  onTap: () => _toggleFilterKey(selectedKeys, null),
                  scopeNode: _filterPanelScopeNode,
                  onEscapeUp: () => _filterFocusNode.requestFocus(),
                  onEscapeDown: () => _filterShowFocusNode.requestFocus(),
                ),
                for (final opt in options)
                  _TvFilterChip(
                    label: '${opt.label} (${opt.count})',
                    active: selectedKeys.contains(opt.key),
                    onTap: () => _toggleFilterKey(selectedKeys, opt.key),
                    scopeNode: _filterPanelScopeNode,
                    onEscapeUp: () => _filterFocusNode.requestFocus(),
                    onEscapeDown: () => _filterShowFocusNode.requestFocus(),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return FocusScope(
      node: _filterPanelScopeNode,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Filter Streams',
                      style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Refine by quality, language, or source provider',
                      style: TextStyle(color: TVTheme.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (_activeFilterAxes > 0)
                TvFocusButton(
                  label: 'Reset',
                  isPrimary: false,
                  focusNode: _filterResetFocusNode,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  fontSize: 12,
                  onPressed: _resetFilters,
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                      _filterFocusNode.requestFocus();
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                      if (_firstFilterChipFocusNode.context != null) {
                        _firstFilterChipFocusNode.requestFocus();
                      }
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                        event.logicalKey == LogicalKeyboardKey.arrowRight) {
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  buildSection('Quality', qualityOpts, _selectedQualities),
                  buildSection('Language', languageOpts, _selectedLanguages),
                  buildSection('Source', sourceOpts, _selectedSources),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          TvFocusButton(
            label: 'Show $matchedCount Stream${matchedCount == 1 ? '' : 's'}',
            isPrimary: true,
            focusNode: _filterShowFocusNode,
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
            fontSize: 13,
            onPressed: () {
              setState(() => _filtersOpen = false);
              _focusListEntryPostFrame();
            },
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                  event.logicalKey == LogicalKeyboardKey.arrowRight ||
                  event.logicalKey == LogicalKeyboardKey.arrowDown) {
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                if (!_filterPanelScopeNode.focusInDirection(TraversalDirection.up)) {
                  _filterFocusNode.requestFocus();
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final qualityOpts = _collectOptions(
      (s) => [s.quality],
      normalizeLowerKey: false,
      customSort: (a, b) {
        final wCmp = _qualitySortWeight(b).compareTo(_qualitySortWeight(a));
        return wCmp != 0 ? wCmp : a.compareTo(b);
      },
    );
    final languageOpts = _collectOptions(
      (s) => s.languages,
      normalizeLowerKey: true,
      labelBuilder: _formatLangLabel,
    );
    final sourceOpts = _collectOptions(
      (s) => [s.provider],
      normalizeLowerKey: true,
    );

    final filtered = _filteredStreams;
    final activeAxes = _activeFilterAxes;
    final hasCurrentInList = filtered.any((item) => item.url == widget.currentStreamUrl);
    final shouldAutoFocusItem = !_didInitialAutoFocus && !_scrapeUiVisible && !_filtersOpen && filtered.isNotEmpty;
    if (shouldAutoFocusItem) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _didInitialAutoFocus = true;
      });
    }

    return FocusScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.tune_rounded, color: TVTheme.primary, size: 22),
              const SizedBox(width: 10),
              const Text(
                'Sources',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              _TvHeaderIconButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Force Rescrape',
                focusNode: _rescrapeFocusNode,
                disabled: _isScraping,
                onPressed: () => _startScrape(rescrape: true),
                onLeft: () {},
                onRight: () => _closeFocusNode.requestFocus(),
                onUp: () {},
                onDown: () {
                  if (_scrapeUiVisible) {
                    (_scrapeError != null ? _scrapeRetryFocusNode : _scrapeCancelFocusNode).requestFocus();
                  } else {
                    _autoSwitchFocusNode.requestFocus();
                  }
                },
              ),
              const SizedBox(width: 8),
              _TvHeaderIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                focusNode: _closeFocusNode,
                onPressed: () => Navigator.pop(context),
                onLeft: () {
                  if (!_isScraping) _rescrapeFocusNode.requestFocus();
                },
                onRight: () {},
                onUp: () {},
                onDown: () {
                  if (_scrapeUiVisible) {
                    (_scrapeError != null ? _scrapeRetryFocusNode : _scrapeCancelFocusNode).requestFocus();
                  } else {
                    _filterFocusNode.requestFocus();
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _TvControlPill(
                focusNode: _autoSwitchFocusNode,
                icon: _autoSwitchEnabled ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                label: 'Auto Fallback',
                active: _autoSwitchEnabled,
                disabled: _isScraping,
                onPressed: () {
                  final next = !_autoSwitchEnabled;
                  setState(() => _autoSwitchEnabled = next);
                  widget.onAutoSwitchChanged?.call(next);
                },
                onLeft: () {},
                onRight: () {
                  if (_hasMoreBatches) {
                    _nextBatchFocusNode.requestFocus();
                  } else {
                    _filterFocusNode.requestFocus();
                  }
                },
                onUp: () => (_isScraping ? _closeFocusNode : _rescrapeFocusNode).requestFocus(),
                onDown: () {
                  if (_scrapeUiVisible) {
                    (_scrapeError != null ? _scrapeRetryFocusNode : _scrapeCancelFocusNode).requestFocus();
                  } else {
                    _focusListEntryPostFrame();
                  }
                },
              ),
              const Spacer(),
              if (_hasMoreBatches) ...[
                _TvControlPill(
                  focusNode: _nextBatchFocusNode,
                  icon: Icons.layers_outlined,
                  label: _isScrapingMore
                      ? 'Batch ${_currentBatch + 1}/$_totalBatches...'
                      : 'Next (${_currentBatch + 1}/$_totalBatches)',
                  active: false,
                  isLoading: _isScrapingMore,
                  disabled: _isScraping,
                  onPressed: _scrapeNextBatch,
                  onLeft: () => _autoSwitchFocusNode.requestFocus(),
                  onRight: () => _filterFocusNode.requestFocus(),
                  onUp: () => _rescrapeFocusNode.requestFocus(),
                  onDown: () {
                    if (_scrapeUiVisible) {
                      (_scrapeError != null ? _scrapeRetryFocusNode : _scrapeCancelFocusNode).requestFocus();
                    } else {
                      _focusListEntryPostFrame();
                    }
                  },
                ),
                const SizedBox(width: 8),
              ],
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _TvControlPill(
                    focusNode: _filterFocusNode,
                    icon: Icons.tune_rounded,
                    label: '',
                    active: _filtersOpen || activeAxes > 0,
                    disabled: _isScraping,
                    onPressed: () {
                      setState(() => _filtersOpen = !_filtersOpen);
                      _focusListEntryPostFrame();
                    },
                    onLeft: () {
                      if (_hasMoreBatches) {
                        _nextBatchFocusNode.requestFocus();
                      } else {
                        _autoSwitchFocusNode.requestFocus();
                      }
                    },
                    onRight: () {},
                    onUp: () => _closeFocusNode.requestFocus(),
                    onDown: () {
                      if (_scrapeUiVisible) {
                        (_scrapeError != null ? _scrapeRetryFocusNode : _scrapeCancelFocusNode).requestFocus();
                      } else {
                        _focusListEntryPostFrame();
                      }
                    },
                  ),
                  if (activeAxes > 0)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: const BoxDecoration(color: TVTheme.primary, shape: BoxShape.circle),
                        child: Text(
                          '$activeAxes',
                          style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _isScraping
                ? _scrapeStatusMessage
                : '${activeAxes > 0 ? "${filtered.length} of ${_availableStreams.length}" : "${_availableStreams.length}"} streams${_totalBatches > 1 ? " · Batch $_currentBatch/$_totalBatches" : ""}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: _isScraping ? TVTheme.primary : TVTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: Colors.white12),
          const SizedBox(height: 12),
          Expanded(
            child: _scrapeUiVisible
                ? SingleChildScrollView(
                    child: TvScrapeProgressView(
                      stage: _scrapeStage,
                      isLoading: _isScraping,
                      stage1Current: _stage1Current,
                      stage1Total: _stage1Total,
                      stage1Healthy: _stage1Healthy,
                      stage2Current: _stage2Current,
                      stage2Total: _stage2Total,
                      stage2Qualified: _stage2Qualified,
                      isBackendFallback: _isBackendFallback,
                      backendFallbackReason: _backendFallbackReason,
                      statusMessage: _scrapeStatusMessage,
                      fatalError: _scrapeError,
                      providerStatuses: _providerStatuses,
                      cancelFocusNode: _scrapeCancelFocusNode,
                      retryFocusNode: _scrapeRetryFocusNode,
                      autofocusCancel: true,
                      compact: true,
                      onUp: () => _closeFocusNode.requestFocus(),
                      onCancel: _cancelScrape,
                      onRetry: () {
                        if (_lastScrapeWasNextBatch) {
                          _scrapeNextBatch();
                        } else {
                          _startScrape(rescrape: true);
                        }
                      },
                    ),
                  )
                : _filtersOpen
                    ? _buildFilterPanel(qualityOpts, languageOpts, sourceOpts, filtered.length)
                    : filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _availableStreams.isEmpty
                                      ? 'No playable streams available.'
                                      : 'No streams match the active filters.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                                ),
                                if (activeAxes > 0) ...[
                                  const SizedBox(height: 14),
                                  TvFocusButton(
                                    label: 'Reset Filters',
                                    isPrimary: false,
                                    focusNode: _emptyResetFocusNode,
                                    autofocus: !_didInitialAutoFocus,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                                    fontSize: 13,
                                    onPressed: () {
                                      _resetFilters();
                                      _focusListEntryPostFrame();
                                    },
                                    onKeyEvent: (_, event) {
                                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                                      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                        _filterFocusNode.requestFocus();
                                        return KeyEventResult.handled;
                                      }
                                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                                          event.logicalKey == LogicalKeyboardKey.arrowRight ||
                                          event.logicalKey == LogicalKeyboardKey.arrowDown) {
                                        return KeyEventResult.handled;
                                      }
                                      return KeyEventResult.ignored;
                                    },
                                  ),
                                ],
                              ],
                            ),
                          )
                        : ListView.separated(
                            controller: _streamsScrollController,
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (ctx, idx) {
                              final s = filtered[idx];
                              final isCurrent = s.url == widget.currentStreamUrl;
                              final isFailed = _isStreamFailed(s);
                              final isFirst = idx == 0;
                              final qColor = isFailed ? TVTheme.textMuted : _qualityColor(s.quality);
                              final pills = <Widget>[];
                              if (isFailed) {
                                pills.add(_sourcePill(
                                  s.failureReason ?? 'Playback failed',
                                  icon: Icons.error_outline_rounded,
                                  color: TVTheme.primary,
                                ));
                              }
                              if (s.formattedSize != null) {
                                pills.add(_sourcePill(s.formattedSize!, icon: Icons.sd_storage_outlined));
                              }
                              if (s.headroomRatio != null) {
                                final h = s.headroomRatio!;
                                pills.add(_sourcePill(
                                  '${h.toStringAsFixed(1)}x',
                                  icon: Icons.speed_rounded,
                                  color: h >= 1.4
                                      ? const Color(0xFF4ADE80)
                                      : h >= 1.0
                                          ? Colors.amberAccent
                                          : Colors.redAccent,
                                ));
                              }
                              if (s.subtitles.isNotEmpty) {
                                pills.add(_sourcePill('${s.subtitles.length} subs', icon: Icons.subtitles_outlined));
                              }
                              for (final lang in s.languages.take(3)) {
                                pills.add(_sourcePill(_formatLangLabel(lang), icon: Icons.translate_rounded));
                              }
                              if (s.batchNumber != null && _totalBatches > 1) {
                                pills.add(_sourcePill('B${s.batchNumber}', icon: Icons.layers_outlined));
                              }

                              return _SourceItemTile(
                                stream: s,
                                isSelected: isCurrent,
                                isFailed: isFailed,
                                qualityColor: qColor,
                                pills: pills,
                                autofocus: shouldAutoFocusItem && (isCurrent || (isFirst && !hasCurrentInList)),
                                focusNode: isFirst ? _firstStreamFocusNode : null,
                                isFirst: isFirst,
                                isLast: idx == filtered.length - 1,
                                onUp: isFirst ? () => _autoSwitchFocusNode.requestFocus() : null,
                                onSelected: () => Navigator.of(context).pop(s),
                              );
                            },
                          ),
          ),
          const SizedBox(height: 10),
          const Center(
            child: Text(
              'Press Back to close',
              style: TextStyle(color: Colors.white38, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sourcePill(String text, {IconData? icon, Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: TVTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color ?? TVTheme.textSecondary),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(color: color ?? Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _TvHeaderIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final FocusNode focusNode;
  final bool disabled;
  final VoidCallback onPressed;
  final VoidCallback onLeft;
  final VoidCallback onRight;
  final VoidCallback onUp;
  final VoidCallback onDown;

  const _TvHeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.focusNode,
    this.disabled = false,
    required this.onPressed,
    required this.onLeft,
    required this.onRight,
    required this.onUp,
    required this.onDown,
  });

  @override
  State<_TvHeaderIconButton> createState() => _TvHeaderIconButtonState();
}

class _TvHeaderIconButtonState extends State<_TvHeaderIconButton> {
  bool _isFocused = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = !widget.disabled && (_isFocused || _isHovered);
    return Focus(
      focusNode: widget.focusNode,
      canRequestFocus: !widget.disabled,
      onFocusChange: (f) => setState(() => _isFocused = f),
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (!widget.disabled && TvShortcuts.isActivateKey(event.logicalKey)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          widget.onLeft();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight();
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
      child: Tooltip(
        message: widget.tooltip,
        child: MouseRegion(
          cursor: widget.disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: GestureDetector(
            onTap: widget.disabled ? null : widget.onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: highlighted ? TVTheme.surfaceElevated : TVTheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _isFocused ? Colors.white : (highlighted ? Colors.white38 : Colors.white12),
                  width: _isFocused ? 2.0 : 1.0,
                ),
                boxShadow: _isFocused
                    ? [BoxShadow(color: TVTheme.primary.withValues(alpha: 0.4), blurRadius: 0, spreadRadius: 1)]
                    : [],
              ),
              child: Icon(
                widget.icon,
                size: 18,
                color: widget.disabled ? Colors.white24 : (highlighted ? Colors.white : Colors.white70),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TvControlPill extends StatefulWidget {
  final FocusNode focusNode;
  final IconData icon;
  final String label;
  final bool active;
  final bool isLoading;
  final bool disabled;
  final VoidCallback onPressed;
  final VoidCallback onLeft;
  final VoidCallback onRight;
  final VoidCallback onUp;
  final VoidCallback onDown;

  const _TvControlPill({
    required this.focusNode,
    required this.icon,
    required this.label,
    required this.active,
    this.isLoading = false,
    this.disabled = false,
    required this.onPressed,
    required this.onLeft,
    required this.onRight,
    required this.onUp,
    required this.onDown,
  });

  @override
  State<_TvControlPill> createState() => _TvControlPillState();
}

class _TvControlPillState extends State<_TvControlPill> {
  bool _isFocused = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = !widget.disabled && (_isFocused || _isHovered);
    return Focus(
      focusNode: widget.focusNode,
      canRequestFocus: !widget.disabled,
      onFocusChange: (f) => setState(() => _isFocused = f),
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (!widget.disabled && TvShortcuts.isActivateKey(event.logicalKey)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          widget.onLeft();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight();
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
      child: MouseRegion(
        cursor: widget.disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.disabled ? null : widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 34,
            padding: EdgeInsets.symmetric(horizontal: widget.label.isEmpty ? 9 : 11),
            decoration: BoxDecoration(
              color: widget.active
                  ? TVTheme.primary.withValues(alpha: highlighted ? 0.28 : 0.16)
                  : (highlighted ? TVTheme.surfaceElevated : TVTheme.surface),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _isFocused
                    ? Colors.white
                    : widget.active
                        ? TVTheme.primary
                        : Colors.white24,
                width: _isFocused ? 2.0 : 1.0,
              ),
              boxShadow: _isFocused
                  ? [BoxShadow(color: TVTheme.primary.withValues(alpha: 0.4), blurRadius: 0, spreadRadius: 1)]
                  : [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.isLoading)
                  const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 2, color: TVTheme.primary),
                  )
                else
                  Icon(
                    widget.icon,
                    size: 15,
                    color: widget.disabled
                        ? Colors.white24
                        : widget.active
                            ? TVTheme.primary
                            : (highlighted ? Colors.white : Colors.white70),
                  ),
                if (widget.label.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: widget.disabled
                          ? Colors.white30
                          : (widget.active || highlighted ? Colors.white : TVTheme.textSecondary),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TvFilterChip extends StatefulWidget {
  final FocusNode? focusNode;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final FocusScopeNode scopeNode;
  final VoidCallback onEscapeUp;
  final VoidCallback onEscapeDown;

  const _TvFilterChip({
    this.focusNode,
    required this.label,
    required this.active,
    required this.onTap,
    required this.scopeNode,
    required this.onEscapeUp,
    required this.onEscapeDown,
  });

  @override
  State<_TvFilterChip> createState() => _TvFilterChipState();
}

class _TvFilterChipState extends State<_TvFilterChip> {
  bool _isFocused = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _isFocused || _isHovered;
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.4,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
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
          widget.scopeNode.focusInDirection(TraversalDirection.left);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.scopeNode.focusInDirection(TraversalDirection.right);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          if (!widget.scopeNode.focusInDirection(TraversalDirection.up)) widget.onEscapeUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          if (!widget.scopeNode.focusInDirection(TraversalDirection.down)) widget.onEscapeDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: widget.active
                  ? TVTheme.primary
                  : (highlighted ? TVTheme.surfaceElevated : TVTheme.surface),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _isFocused
                    ? Colors.white
                    : widget.active
                        ? TVTheme.primary
                        : Colors.white24,
                width: _isFocused ? 2.0 : 1.0,
              ),
              boxShadow: _isFocused
                  ? [BoxShadow(color: TVTheme.primary.withValues(alpha: 0.4), blurRadius: 0, spreadRadius: 1)]
                  : [],
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: (widget.active || highlighted) ? Colors.white : TVTheme.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceItemTile extends StatefulWidget {
  final FocusNode? focusNode;
  final StreamSource stream;
  final bool isSelected;
  final bool isFailed;
  final Color qualityColor;
  final List<Widget> pills;
  final bool autofocus;
  final bool isFirst;
  final bool isLast;
  final VoidCallback? onUp;
  final VoidCallback onSelected;

  const _SourceItemTile({
    this.focusNode,
    required this.stream,
    required this.isSelected,
    required this.isFailed,
    required this.qualityColor,
    required this.pills,
    required this.autofocus,
    this.isFirst = false,
    this.isLast = false,
    this.onUp,
    required this.onSelected,
  });

  @override
  State<_SourceItemTile> createState() => _SourceItemTileState();
}

class _SourceItemTileState extends State<_SourceItemTile> {
  bool _isFocused = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.stream;
    final highlighted = _isFocused || _isHovered;

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (TvShortcuts.isActivateKey(event.logicalKey)) {
          widget.onSelected();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          return KeyEventResult.handled;
        }
        if (widget.isFirst && event.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onUp?.call();
          return KeyEventResult.handled;
        }
        if (widget.isLast && event.logicalKey == LogicalKeyboardKey.arrowDown) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Opacity(
        opacity: widget.isFailed ? 0.62 : 1.0,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: GestureDetector(
            onTap: widget.onSelected,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _isFocused
                    ? TVTheme.primary.withValues(alpha: 0.22)
                    : widget.isSelected
                        ? TVTheme.primary.withValues(alpha: 0.14)
                        : highlighted
                            ? TVTheme.surfaceElevated
                            : TVTheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _isFocused
                      ? Colors.white
                      : widget.isSelected
                          ? TVTheme.primary
                          : widget.isFailed
                              ? TVTheme.primary.withValues(alpha: 0.4)
                              : Colors.white12,
                  width: _isFocused ? 2.0 : (widget.isSelected ? 1.5 : 1.0),
                ),
                boxShadow: _isFocused
                    ? [
                        BoxShadow(
                          color: TVTheme.primary.withValues(alpha: 0.35),
                          blurRadius: 0,
                          spreadRadius: 1,
                        ),
                      ]
                    : [],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: widget.qualityColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: widget.qualityColor.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          s.quality.isNotEmpty ? s.quality : 'HD',
                          style: TextStyle(color: widget.qualityColor, fontSize: 10.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.provider,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (widget.isSelected)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: TVTheme.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Playing',
                            style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                  if (widget.pills.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: widget.pills),
                  ],
                  if (s.filename != null && s.filename!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      s.filename!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _isFocused ? Colors.white70 : TVTheme.textMuted,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EpisodesPickerDialog extends StatefulWidget {
  final String imdbId;
  final int? tmdbId;
  final String? originalLanguage;
  final int currentSeason;
  final int? currentEpisode;
  final List<SeasonSummary> seasonsList;
  final TvSeason? initialSeason;
  final Future<TvSeason?> Function(int seasonNum)? onSeasonChanged;

  const EpisodesPickerDialog({
    super.key,
    required this.imdbId,
    this.tmdbId,
    this.originalLanguage,
    required this.currentSeason,
    this.currentEpisode,
    required this.seasonsList,
    this.initialSeason,
    this.onSeasonChanged,
  });

  static Future<TvEpisode?> show({
    required BuildContext context,
    required String imdbId,
    int? tmdbId,
    String? originalLanguage,
    required int currentSeason,
    int? currentEpisode,
    required List<SeasonSummary> seasonsList,
    TvSeason? initialSeason,
    Future<TvSeason?> Function(int seasonNum)? onSeasonChanged,
  }) {
    return showSidePanelDialog<TvEpisode>(
      context: context,
      barrierLabel: 'Dismiss Episodes',
      width: 440,
      builder: (ctx) => EpisodesPickerDialog(
        imdbId: imdbId,
        tmdbId: tmdbId,
        originalLanguage: originalLanguage,
        currentSeason: currentSeason,
        currentEpisode: currentEpisode,
        seasonsList: seasonsList,
        initialSeason: initialSeason,
        onSeasonChanged: onSeasonChanged,
      ),
    );
  }

  @override
  State<EpisodesPickerDialog> createState() => _EpisodesPickerDialogState();
}

class _EpisodesPickerDialogState extends State<EpisodesPickerDialog> {
  static const int _chunkSize = 24;

  late int _selectedSeason;
  int _selectedChunk = 0;
  TvSeason? _currentSeasonData;
  bool _isLoadingSeason = false;

  final FocusNode _closeFocusNode = FocusNode();
  final FocusNode _firstEpisodeFocusNode = FocusNode();
  final Map<int, FocusNode> _seasonChipNodes = {};
  final Map<int, FocusNode> _chunkChipNodes = {};

  @override
  void initState() {
    super.initState();
    _selectedSeason = widget.currentSeason;
    _currentSeasonData = widget.initialSeason;
    if (_currentSeasonData == null) {
      _loadSeason(_selectedSeason);
    }
  }

  @override
  void dispose() {
    _closeFocusNode.dispose();
    _firstEpisodeFocusNode.dispose();
    for (final n in _seasonChipNodes.values) {
      n.dispose();
    }
    for (final n in _chunkChipNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _seasonNode(int seasonNum) =>
      _seasonChipNodes.putIfAbsent(seasonNum, () => FocusNode());

  FocusNode _chunkNode(int chunkIdx) =>
      _chunkChipNodes.putIfAbsent(chunkIdx, () => FocusNode());

  Future<void> _loadSeason(int seasonNum) async {
    setState(() {
      _isLoadingSeason = true;
      _selectedSeason = seasonNum;
      _selectedChunk = 0;
    });

    try {
      if (widget.onSeasonChanged != null) {
        final season = await widget.onSeasonChanged!(seasonNum);
        if (mounted) {
          setState(() {
            _currentSeasonData = season;
          });
        }
        return;
      }

      int? tmdbId = widget.tmdbId;
      if ((tmdbId == null || tmdbId == 0) && widget.imdbId.isNotEmpty) {
        final resolved = await ApiClient.instance.resolveMovies([widget.imdbId], mediaType: 'tv');
        if (resolved.isNotEmpty && resolved.first.tmdbId != null && resolved.first.tmdbId! > 0) {
          tmdbId = resolved.first.tmdbId;
        }
      }
      if (tmdbId != null && tmdbId > 0) {
        final season = await ApiClient.instance.getTvSeason(tmdbId, seasonNum);
        if (mounted) {
          setState(() {
            _currentSeasonData = season;
          });
        }
        return;
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingSeason = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final episodes = _currentSeasonData?.episodes ?? [];
    final sortedSeasons = List<SeasonSummary>.from(widget.seasonsList)
      ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    final totalChunks = episodes.isEmpty ? 1 : (episodes.length / _chunkSize).ceil();
    final safeChunk = _selectedChunk.clamp(0, totalChunks - 1);
    final chunkStart = safeChunk * _chunkSize;
    final chunkEnd = (chunkStart + _chunkSize).clamp(0, episodes.length);
    final visibleEpisodes = episodes.sublist(chunkStart, chunkEnd);

    void focusTopList() {
      if (_firstEpisodeFocusNode.context != null) _firstEpisodeFocusNode.requestFocus();
    }

    return FocusScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.video_library_rounded, color: TVTheme.primary, size: 24),
              const SizedBox(width: 12),
              const Text(
                'Episodes',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              if (_isLoadingSeason)
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(color: TVTheme.primary, strokeWidth: 2),
                  ),
                ),
              _TvHeaderIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                focusNode: _closeFocusNode,
                onPressed: () => Navigator.pop(context),
                onLeft: () {},
                onRight: () {},
                onUp: () {},
                onDown: () {
                  if (sortedSeasons.length > 1) {
                    _seasonNode(_selectedSeason).requestFocus();
                  } else if (totalChunks > 1) {
                    _chunkNode(safeChunk).requestFocus();
                  } else {
                    focusTopList();
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _currentSeasonData?.name.isNotEmpty == true
                ? '${_currentSeasonData!.name.toUpperCase()}  •  ${episodes.length} EPISODES'
                : 'SEASON $_selectedSeason  •  ${episodes.length} EPISODES',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white38,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
            ),
          ),
          if (sortedSeasons.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: sortedSeasons.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final s = sortedSeasons[idx];
                  final active = s.seasonNumber == _selectedSeason;
                  return _TvControlPill(
                    focusNode: _seasonNode(s.seasonNumber),
                    icon: Icons.folder_outlined,
                    label: s.name.isNotEmpty ? s.name : 'S${s.seasonNumber}',
                    active: active,
                    onPressed: () {
                      if (s.seasonNumber != _selectedSeason) _loadSeason(s.seasonNumber);
                    },
                    onLeft: () {
                      if (idx > 0) _seasonNode(sortedSeasons[idx - 1].seasonNumber).requestFocus();
                    },
                    onRight: () {
                      if (idx < sortedSeasons.length - 1) {
                        _seasonNode(sortedSeasons[idx + 1].seasonNumber).requestFocus();
                      }
                    },
                    onUp: () => _closeFocusNode.requestFocus(),
                    onDown: () {
                      if (totalChunks > 1) {
                        _chunkNode(safeChunk).requestFocus();
                      } else {
                        focusTopList();
                      }
                    },
                  );
                },
              ),
            ),
          ],
          if (totalChunks > 1 && !_isLoadingSeason) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: totalChunks,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, chunkIdx) {
                  final startNum = chunkIdx * _chunkSize + 1;
                  final endNum = ((chunkIdx + 1) * _chunkSize).clamp(1, episodes.length);
                  return _TvControlPill(
                    focusNode: _chunkNode(chunkIdx),
                    icon: Icons.view_list_rounded,
                    label: '$startNum-$endNum',
                    active: chunkIdx == safeChunk,
                    onPressed: () => setState(() => _selectedChunk = chunkIdx),
                    onLeft: () {
                      if (chunkIdx > 0) _chunkNode(chunkIdx - 1).requestFocus();
                    },
                    onRight: () {
                      if (chunkIdx < totalChunks - 1) _chunkNode(chunkIdx + 1).requestFocus();
                    },
                    onUp: () {
                      if (sortedSeasons.length > 1) {
                        _seasonNode(_selectedSeason).requestFocus();
                      } else {
                        _closeFocusNode.requestFocus();
                      }
                    },
                    onDown: focusTopList,
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1, color: Colors.white12),
          const SizedBox(height: 12),
          Expanded(
            child: _isLoadingSeason
                ? const Center(
                    child: CircularProgressIndicator(color: TVTheme.primary, strokeWidth: 3),
                  )
                : visibleEpisodes.isEmpty
                    ? const Center(
                        child: Text('No episodes found', style: TextStyle(color: Colors.white70)),
                      )
                    : ListView.separated(
                        itemCount: visibleEpisodes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          final ep = visibleEpisodes[idx];
                          final isPlayingThis = ep.episodeNumber == widget.currentEpisode &&
                              _selectedSeason == widget.currentSeason;
                          final subtitleParts = <String>[];
                          if (ep.formattedRuntime.isNotEmpty) subtitleParts.add(ep.formattedRuntime);
                          if (ep.formattedAirDate.isNotEmpty) {
                            subtitleParts.add(ep.isUpcoming ? 'Airs ${ep.formattedAirDate}' : ep.formattedAirDate);
                          }
                          if (ep.isUpcoming) subtitleParts.add('Unreleased');

                          return _DialogTile(
                            focusNode: idx == 0 ? _firstEpisodeFocusNode : null,
                            autofocus: isPlayingThis ||
                                (idx == 0 &&
                                    !visibleEpisodes.any((e) =>
                                        e.episodeNumber == widget.currentEpisode &&
                                        _selectedSeason == widget.currentSeason)),
                            label: 'E${ep.episodeNumber}: ${ep.name}',
                            subtitle: subtitleParts.isNotEmpty ? subtitleParts.join(' • ') : null,
                            isSelected: isPlayingThis,
                            enabled: !ep.isUpcoming,
                            isFirst: idx == 0,
                            isLast: idx == visibleEpisodes.length - 1,
                            onUp: () {
                              if (totalChunks > 1) {
                                _chunkNode(safeChunk).requestFocus();
                              } else if (sortedSeasons.length > 1) {
                                _seasonNode(_selectedSeason).requestFocus();
                              } else {
                                _closeFocusNode.requestFocus();
                              }
                            },
                            onSelected: () {
                              if (!ep.isUpcoming) Navigator.of(context).pop(ep);
                            },
                          );
                        },
                      ),
          ),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'Press Back to close',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogTile extends StatefulWidget {
  final FocusNode? focusNode;
  final String label;
  final String? subtitle;
  final bool isSelected;
  final bool enabled;
  final bool autofocus;
  final bool isFirst;
  final bool isLast;
  final VoidCallback? onUp;
  final VoidCallback onSelected;

  const _DialogTile({
    this.focusNode,
    required this.label,
    this.subtitle,
    this.isSelected = false,
    this.enabled = true,
    this.autofocus = false,
    this.isFirst = false,
    this.isLast = false,
    this.onUp,
    required this.onSelected,
  });

  @override
  State<_DialogTile> createState() => _DialogTileState();
}

class _DialogTileState extends State<_DialogTile> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (focused) {
        setState(() => _isFocused = focused);
        if (focused) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (TvShortcuts.isActivateKey(event.logicalKey)) {
            if (widget.enabled) widget.onSelected();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
              event.logicalKey == LogicalKeyboardKey.arrowRight) {
            return KeyEventResult.handled;
          }
          if (widget.isFirst && event.logicalKey == LogicalKeyboardKey.arrowUp) {
            if (widget.onUp != null) {
              widget.onUp!();
            }
            return KeyEventResult.handled;
          }
          if (widget.isLast && event.logicalKey == LogicalKeyboardKey.arrowDown) {
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.55,
        child: GestureDetector(
          onTap: widget.enabled ? widget.onSelected : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: _isFocused
                ? TVTheme.primary.withValues(alpha: 0.25)
                : widget.isSelected
                    ? TVTheme.surfaceElevated
                    : TVTheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isFocused ? Colors.white : Colors.transparent,
              width: 2,
            ),
            boxShadow: _isFocused
                ? [
                    BoxShadow(
                      color: TVTheme.primary.withValues(alpha: 0.35),
                      blurRadius: 0,
                      spreadRadius: 1,
                    ),
                  ]
                : [],
          ),
          child: Row(
            children: [
              Icon(
                widget.isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: _isFocused
                    ? Colors.white
                    : widget.isSelected
                        ? TVTheme.primary
                        : Colors.white38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: (widget.isSelected || _isFocused) ? FontWeight.bold : FontWeight.normal,
                        fontSize: 14,
                      ),
                    ),
                    if (widget.subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _isFocused ? Colors.white.withValues(alpha: 0.85) : TVTheme.textSecondary,
                          fontSize: 12,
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
    );
  }
}
