import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import 'tv_focus_button.dart';

class TvScrapeProgressView extends StatelessWidget {
  final int stage;
  final bool isLoading;
  final int stage1Current;
  final int stage1Total;
  final int stage1Healthy;
  final int stage2Current;
  final int stage2Total;
  final int stage2Qualified;
  final bool isBackendFallback;
  final String? backendFallbackReason;
  final String statusMessage;
  final String? fatalError;
  final Map<String, ({StreamProgressStatus status, int count})> providerStatuses;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final FocusNode? retryFocusNode;
  final FocusNode? cancelFocusNode;
  final VoidCallback? onUp;
  final bool autofocusCancel;
  final bool compact;

  const TvScrapeProgressView({
    super.key,
    required this.stage,
    required this.isLoading,
    required this.stage1Current,
    required this.stage1Total,
    required this.stage1Healthy,
    required this.stage2Current,
    required this.stage2Total,
    required this.stage2Qualified,
    this.isBackendFallback = false,
    this.backendFallbackReason,
    required this.statusMessage,
    this.fatalError,
    required this.providerStatuses,
    this.onCancel,
    this.onRetry,
    this.retryFocusNode,
    this.cancelFocusNode,
    this.onUp,
    this.autofocusCancel = true,
    this.compact = false,
  });

  Widget _buildStagePill({
    required String title,
    required String stats,
    required bool isActive,
    required bool isDone,
  }) {
    Color bg = Colors.white10;
    Color border = Colors.white12;
    Color textColor = TVTheme.textMuted;
    Color statsColor = TVTheme.textMuted;
    Widget icon = const SizedBox.shrink();

    if (isDone) {
      bg = Colors.white.withValues(alpha: 0.08);
      border = Colors.white24;
      textColor = Colors.white;
      statsColor = Colors.white70;
      icon = const Padding(
        padding: EdgeInsets.only(right: 6),
        child: Icon(Icons.check, size: 13, color: Colors.white),
      );
    } else if (isActive) {
      bg = TVTheme.primary.withValues(alpha: 0.18);
      border = TVTheme.primary;
      textColor = Colors.white;
      statsColor = TVTheme.accentGlow;
      icon = const Padding(
        padding: EdgeInsets.only(right: 6),
        child: SizedBox(
          width: 10,
          height: 10,
          child: CircularProgressIndicator(strokeWidth: 2, color: TVTheme.primary),
        ),
      );
    }

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            icon,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isActive || isDone ? FontWeight.bold : FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  Text(
                    stats,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                      color: statsColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  KeyEventResult _handleActionKey(
    KeyEvent event, {
    VoidCallback? onLeft,
    VoidCallback? onRight,
  }) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      onLeft?.call();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      onRight?.call();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      onUp?.call();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final totalFound = providerStatuses.values
        .where((s) => s.status == StreamProgressStatus.resolved)
        .fold<int>(0, (sum, item) => sum + item.count);

    double? progressValue;
    if (stage == 1 && stage1Total > 0) {
      progressValue = (stage1Current / stage1Total) * 0.5;
    } else if (stage == 2 && stage2Total > 0) {
      progressValue = 0.5 + (stage2Current / stage2Total) * 0.5;
    }

    final stage1Stats = stage1Total > 0
        ? '$stage1Current/$stage1Total verified ($stage1Healthy ok)'
        : (stage == 0 ? 'Pending' : 'Starting...');

    final stage2Stats = stage2Total > 0
        ? '$stage2Current/$stage2Total tested ($stage2Qualified qual)'
        : (stage < 2 ? 'Pending' : 'Testing...');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact && totalFound > 0) ...[
          Row(
            children: [
              const Icon(Icons.stream, color: TVTheme.primary, size: 16),
              const SizedBox(width: 8),
              const Text(
                'Scraping & Probing',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: TVTheme.primary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: TVTheme.primary.withValues(alpha: 0.6)),
                ),
                child: Text(
                  '$totalFound found',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            _buildStagePill(
              title: '1. Health Gate',
              stats: stage1Stats,
              isActive: stage == 1,
              isDone: stage > 1,
            ),
            const SizedBox(width: 8),
            _buildStagePill(
              title: '2. Speed Probing',
              stats: stage2Stats,
              isActive: stage == 2,
              isDone: !isLoading && fatalError == null,
            ),
          ],
        ),
        if (isBackendFallback) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: TVTheme.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: TVTheme.primary.withValues(alpha: 0.6), width: 1.5),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_sync, size: 20, color: TVTheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'FALLING BACK TO BACKEND SERVER',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: TVTheme.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        backendFallbackReason != null
                            ? '$backendFallbackReason. Querying server-side scrapers...'
                            : 'No client streams found. Querying server-side scrapers...',
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (fatalError != null) ...[
          Text(
            fatalError!,
            style: const TextStyle(fontSize: 13, color: Colors.redAccent),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (onCancel != null)
                TvFocusButton(
                  label: 'Cancel',
                  isPrimary: false,
                  focusNode: cancelFocusNode,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  fontSize: 13,
                  onPressed: onCancel!,
                  onKeyEvent: (_, event) => _handleActionKey(
                    event,
                    onRight: () => retryFocusNode?.requestFocus(),
                  ),
                ),
              if (onCancel != null && onRetry != null) const SizedBox(width: 12),
              if (onRetry != null)
                TvFocusButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  isPrimary: true,
                  focusNode: retryFocusNode,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  fontSize: 13,
                  onPressed: onRetry!,
                  onKeyEvent: (_, event) => _handleActionKey(
                    event,
                    onLeft: () => cancelFocusNode?.requestFocus(),
                  ),
                ),
            ],
          ),
        ] else ...[
          Text(
            statusMessage,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: TVTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: progressValue?.clamp(0.0, 1.0),
            color: TVTheme.primary,
            backgroundColor: Colors.white12,
          ),
          if (providerStatuses.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: providerStatuses.entries.map((entry) {
                final isResolved = entry.value.status == StreamProgressStatus.resolved;
                final isSearching = entry.value.status == StreamProgressStatus.searching;
                final count = entry.value.count;
                return Container(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 5 : 6),
                  decoration: BoxDecoration(
                    color: isResolved
                        ? (count > 0 ? TVTheme.primary.withValues(alpha: 0.15) : Colors.white10)
                        : isSearching
                            ? Colors.white10
                            : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isResolved
                          ? (count > 0 ? TVTheme.primary.withValues(alpha: 0.5) : Colors.white24)
                          : isSearching
                              ? Colors.white38
                              : Colors.white12,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isSearching)
                        const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(strokeWidth: 2, color: TVTheme.primary),
                          ),
                        ),
                      Text(
                        entry.key,
                        style: TextStyle(
                          fontSize: compact ? 11 : 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: isResolved && count > 0 ? TVTheme.primary : Colors.white12,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isResolved
                              ? '$count'
                              : isSearching
                                  ? '...'
                                  : '0',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isResolved && count > 0 ? Colors.white : TVTheme.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
          if (onCancel != null) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              child: TvFocusButton(
                label: 'Cancel',
                isPrimary: false,
                focusNode: cancelFocusNode,
                autofocus: autofocusCancel,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                fontSize: 13,
                onPressed: onCancel!,
                onKeyEvent: (_, event) => _handleActionKey(event),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class StreamSelector {
  static Future<StreamSource?> showModal({
    required BuildContext context,
    required String title,
    List<StreamSource> streams = const [],
    String? imdbId,
    int? tmdbId,
    String mediaType = 'movie',
    int? season,
    int? episode,
    TvSeason? seasonData,
    TvEpisode? episodeData,
    int? year,
    List<String> genres = const [],
    String? originalLanguage,
    String? defaultLanguage,
    bool refresh = false,
    int? runtimeMinutes,
    bool autoPlay = false,
    int? batchNumber,
    ValueChanged<List<StreamSource>>? onStreamsLoaded,
    ValueChanged<String>? onError,
  }) {
    return showDialog<StreamSource>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      builder: (ctx) {
        return _StreamSelectorDialog(
          title: title,
          initialStreams: streams,
          imdbId: imdbId,
          tmdbId: tmdbId,
          mediaType: mediaType,
          season: season,
          episode: episode,
          seasonData: seasonData,
          episodeData: episodeData,
          year: year,
          genres: genres,
          originalLanguage: originalLanguage,
          defaultLanguage: defaultLanguage,
          refresh: refresh,
          runtimeMinutes: runtimeMinutes,
          autoPlay: autoPlay,
          batchNumber: batchNumber,
          onStreamsLoaded: onStreamsLoaded,
          onError: onError,
        );
      },
    );
  }
}

class _StreamSelectorDialog extends StatefulWidget {
  final String title;
  final List<StreamSource> initialStreams;
  final String? imdbId;
  final int? tmdbId;
  final String mediaType;
  final int? season;
  final int? episode;
  final TvSeason? seasonData;
  final TvEpisode? episodeData;
  final int? year;
  final List<String> genres;
  final String? originalLanguage;
  final String? defaultLanguage;
  final bool refresh;
  final int? runtimeMinutes;
  final bool autoPlay;
  final int? batchNumber;
  final ValueChanged<List<StreamSource>>? onStreamsLoaded;
  final ValueChanged<String>? onError;

  const _StreamSelectorDialog({
    required this.title,
    required this.initialStreams,
    this.imdbId,
    this.tmdbId,
    required this.mediaType,
    this.season,
    this.episode,
    this.seasonData,
    this.episodeData,
    this.year,
    this.genres = const [],
    this.originalLanguage,
    this.defaultLanguage,
    this.refresh = false,
    this.runtimeMinutes,
    this.autoPlay = false,
    this.batchNumber,
    this.onStreamsLoaded,
    this.onError,
  });

  @override
  State<_StreamSelectorDialog> createState() => _StreamSelectorDialogState();
}

class _StreamSelectorDialogState extends State<_StreamSelectorDialog> {
  bool _isLoading = true;
  bool _isBackendFallback = false;
  String? _backendFallbackReason;
  String _statusMessage = 'Connecting to scrapers...';
  int _stage = 0; // 0: Scraping, 1: Health Gate, 2: Speed Probing
  int _stage1Current = 0;
  int _stage1Total = 0;
  int _stage1Healthy = 0;
  int _stage2Current = 0;
  int _stage2Total = 0;
  int _stage2Qualified = 0;
  final Map<String, ({StreamProgressStatus status, int count})> _providerStatuses = {};
  final FocusNode _retryFocus = FocusNode();
  final FocusNode _cancelFocus = FocusNode();
  String? _fatalError;
  SourceOrchestrator? _orchestrator;

  @override
  void initState() {
    super.initState();
    _startFetching();
  }

  void _startFetching({bool isRetry = false}) async {
    setState(() {
      _isLoading = true;
      _isBackendFallback = false;
      _backendFallbackReason = null;
      _fatalError = null;
      _stage = 0;
      _stage1Current = 0;
      _stage1Total = 0;
      _stage1Healthy = 0;
      _stage2Current = 0;
      _stage2Total = 0;
      _stage2Qualified = 0;
      _providerStatuses.clear();
      _statusMessage = widget.batchNumber != null
          ? 'Searching Batch ${widget.batchNumber} scrapers for ${widget.title}...'
          : 'Searching scrapers for ${widget.title}...';
    });

    final orchestrator = await SourceOrchestrator.createRemoteOrchestrator();
    if (!mounted) {
      orchestrator.cancel();
      return;
    }
    _orchestrator = orchestrator;
    final target = await MediaScrapeTarget.resolve(
      imdbId: widget.imdbId ?? '',
      tmdbId: widget.tmdbId,
      title: widget.title,
      mediaType: widget.mediaType,
      season: widget.season,
      episode: widget.episode,
      year: widget.year,
      genres: widget.genres,
      originalLanguage: widget.originalLanguage,
      defaultLanguage: widget.defaultLanguage,
      seasonData: widget.seasonData,
      episodeData: widget.episodeData,
    );
    if (!mounted) {
      orchestrator.cancel();
      return;
    }

    try {
      final List<StreamSource> allStreams;
      if (widget.batchNumber != null) {
        final res = await orchestrator.scrapeBatch(
          target: target,
          batchNumber: widget.batchNumber!,
          onProgress: (msg) {
            if (!mounted) return;
            setState(() => _statusMessage = msg);
          },
          onStageProgress: (event) {
            if (!mounted) return;
            setState(() {
              _stage = event.stage;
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
          },
          onProviderStatus: (provider, status, count) {
            if (!mounted) return;
            setState(() {
              _providerStatuses[provider] = (status: status, count: count);
            });
          },
        );
        allStreams = res.streams;
      } else {
        allStreams = await orchestrator.scrapeWithBackendFallback(
          target: target,
          onProgress: (msg) {
            if (!mounted) return;
            setState(() => _statusMessage = msg);
          },
          onStageProgress: (event) {
            if (!mounted) return;
            setState(() {
              _stage = event.stage;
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
          },
          onProviderStatus: (provider, status, count) {
            if (!mounted) return;
            setState(() {
              _providerStatuses[provider] = (status: status, count: count);
            });
          },
          onBackendFallback: (reason) {
            if (!mounted) return;
            setState(() {
              _isBackendFallback = true;
              _backendFallbackReason = reason;
            });
          },
        );
      }

      if (!mounted) return;

      if (allStreams.isEmpty) {
        widget.onStreamsLoaded?.call([]);
        if (widget.batchNumber != null && !widget.autoPlay) {
          Navigator.of(context).pop(null);
          return;
        }
        setState(() {
          _isLoading = false;
          _fatalError = 'No playable streams found for this title.';
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _retryFocus.requestFocus();
        });
        return;
      }

      widget.onStreamsLoaded?.call(allStreams);

      if (mounted) {
        if (widget.autoPlay) {
          Navigator.of(context).pop(allStreams.first);
        } else {
          Navigator.of(context).pop(null);
        }
      }
    } catch (err) {
      if (!mounted) return;
      final isOnline = await StreamRanker.checkInternetReachability();
      if (!mounted) return;
      final displayErr = !isOnline
          ? 'Network error: Check Wi-Fi or Ethernet connection.'
          : 'Scrapers temporarily unavailable ($err).';

      if (widget.autoPlay) {
        Navigator.of(context).pop(null);
        widget.onError?.call(displayErr);
        return;
      }

      setState(() {
        _isLoading = false;
        _fatalError = displayErr;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _retryFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _orchestrator?.cancel();
    _retryFocus.dispose();
    _cancelFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalFound = _providerStatuses.values
        .where((s) => s.status == StreamProgressStatus.resolved)
        .fold<int>(0, (sum, item) => sum + item.count);

    return Dialog(
      backgroundColor: TVTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: TVTheme.borderRadiusMd),
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.stream, color: TVTheme.primary, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.autoPlay ? 'Finding Streams: ${widget.title}' : 'Scraping Sources: ${widget.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (totalFound > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: TVTheme.primary.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: TVTheme.primary.withValues(alpha: 0.6)),
                    ),
                    child: Text(
                      '$totalFound found',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            TvScrapeProgressView(
              stage: _stage,
              isLoading: _isLoading,
              stage1Current: _stage1Current,
              stage1Total: _stage1Total,
              stage1Healthy: _stage1Healthy,
              stage2Current: _stage2Current,
              stage2Total: _stage2Total,
              stage2Qualified: _stage2Qualified,
              isBackendFallback: _isBackendFallback,
              backendFallbackReason: _backendFallbackReason,
              statusMessage: _statusMessage,
              fatalError: _fatalError,
              providerStatuses: _providerStatuses,
              cancelFocusNode: _cancelFocus,
              retryFocusNode: _retryFocus,
              onCancel: () => Navigator.of(context).pop(null),
              onRetry: () => _startFetching(isRetry: true),
            ),
          ],
        ),
      ),
    );
  }
}
