import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack;
import 'package:shared_core/shared_core.dart' hide SubtitleTrack;
import '../theme.dart';

enum PlayerDrawerKind { none, episodes, sources, subtitles, audio }

class PlayerDrawerShell extends StatelessWidget {
  final String title;
  final Widget? headerTrailing;
  final VoidCallback onClose;
  final Widget child;

  const PlayerDrawerShell({
    super.key,
    required this.title,
    this.headerTrailing,
    required this.onClose,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final drawerWidth = (screenW * 0.44).clamp(340.0, 420.0);

    return Positioned.fill(
      child: Stack(
        children: [
          GestureDetector(
            onTap: onClose,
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
                child: SafeArea(
                  left: false,
                  top: false,
                  bottom: false,
                  child: Column(
                    children: [
                      Container(
                        height: 48,
                        padding: const EdgeInsets.only(left: 14, right: 6),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: MobileTheme.borderSubtle)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (headerTrailing != null) headerTrailing!,
                            IconButton(
                              icon: const Icon(Icons.close_rounded, color: MobileTheme.textSecondary, size: 20),
                              onPressed: onClose,
                            ),
                          ],
                        ),
                      ),
                      Expanded(child: child),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SourcesDrawerContent extends StatefulWidget {
  final List<StreamSource> streams;
  final String currentStreamUrl;
  final Set<String> failedStreamUrls;
  final bool autoSwitchEnabled;
  final ValueChanged<bool> onAutoSwitchChanged;
  final bool isRefreshing;
  final bool isScrapingMore;
  final int currentBatch;
  final int totalBatches;
  final String statusMessage;
  final ValueChanged<StreamSource> onSelectStream;
  final VoidCallback onRefresh;
  final VoidCallback? onScrapeMore;

  const SourcesDrawerContent({
    super.key,
    required this.streams,
    required this.currentStreamUrl,
    this.failedStreamUrls = const {},
    required this.autoSwitchEnabled,
    required this.onAutoSwitchChanged,
    required this.isRefreshing,
    this.isScrapingMore = false,
    this.currentBatch = 1,
    this.totalBatches = 1,
    required this.statusMessage,
    required this.onSelectStream,
    required this.onRefresh,
    this.onScrapeMore,
  });

  @override
  State<SourcesDrawerContent> createState() => _SourcesDrawerContentState();
}

class _FilterOption {
  final String key;
  final String label;
  final int count;

  const _FilterOption(this.key, this.label, this.count);
}

class _SourcesDrawerContentState extends State<SourcesDrawerContent> {
  final Set<String> _selectedQualities = {};
  final Set<String> _selectedLanguages = {};
  final Set<String> _selectedSources = {};
  bool _filtersOpen = false;
  String? _copiedUrl;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SourcesDrawerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.streams, widget.streams)) {
      _pruneStaleFilters();
    }
  }

  void _pruneStaleFilters() {
    final validQualities = widget.streams.map((s) => s.quality.trim()).where((q) => q.isNotEmpty).toSet();
    final validLangs = widget.streams.expand((s) => s.languages).map((l) => l.trim().toLowerCase()).where((l) => l.isNotEmpty).toSet();
    final validSources = widget.streams.map((s) => s.provider.trim().toLowerCase()).where((p) => p.isNotEmpty).toSet();
    _selectedQualities.removeWhere((k) => !validQualities.contains(k));
    _selectedLanguages.removeWhere((k) => !validLangs.contains(k));
    _selectedSources.removeWhere((k) => !validSources.contains(k));
  }

  int get _activeFilterAxes =>
      (_selectedQualities.isNotEmpty ? 1 : 0) +
      (_selectedLanguages.isNotEmpty ? 1 : 0) +
      (_selectedSources.isNotEmpty ? 1 : 0);

  void _resetFilters() {
    setState(() {
      _selectedQualities.clear();
      _selectedLanguages.clear();
      _selectedSources.clear();
    });
  }

  void _toggleFilterKey(Set<String> target, String key) {
    setState(() {
      if (!target.add(key)) target.remove(key);
    });
  }

  int _qualitySortWeight(String q) {
    final lower = q.toLowerCase();
    if (lower.contains('4k') || lower.contains('2160') || lower.contains('uhd')) return 4;
    if (lower.contains('1080') || lower.contains('fhd')) return 3;
    if (lower.contains('720') || lower.contains('hd')) return 2;
    if (lower.contains('480') || lower.contains('sd')) return 1;
    return 0;
  }

  String _formatLangLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }

  List<_FilterOption> _collectOptions(
    Iterable<String> Function(StreamSource s) extractor, {
    required bool normalizeLowerKey,
    int Function(String a, String b)? customSort,
    String Function(String raw)? labelBuilder,
  }) {
    final counts = <String, int>{};
    final labels = <String, String>{};
    for (final s in widget.streams) {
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
      ..sort(customSort ?? (a, b) => labels[a]!.toLowerCase().compareTo(labels[b]!.toLowerCase()));
    return keys.map((k) => _FilterOption(k, labels[k]!, counts[k]!)).toList();
  }

  void _copyUrl(String url) {
    Clipboard.setData(ClipboardData(text: url));
    _copiedTimer?.cancel();
    setState(() => _copiedUrl = url);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedUrl = null);
    });
  }

  Color _qualityColor(String q) {
    final lower = q.toLowerCase();
    if (lower.contains('4k') || lower.contains('2160') || lower.contains('uhd')) return const Color(0xFFF59E0B);
    if (lower.contains('1080') || lower.contains('fhd')) return const Color(0xFF3B82F6);
    if (lower.contains('720') || lower.contains('hd')) return const Color(0xFF10B981);
    return MobileTheme.textSecondary;
  }

  bool _isStreamFailed(StreamSource s) =>
      s.isFailed || widget.failedStreamUrls.contains(s.url);

  bool _matchesFilters(StreamSource s) {
    if (_selectedQualities.isNotEmpty && !_selectedQualities.contains(s.quality.trim())) return false;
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
    final base = widget.streams.where(_matchesFilters).toList();
    final active = base.where((s) => !_isStreamFailed(s)).toList();
    final failed = base.where(_isStreamFailed).toList();
    return [...active, ...failed];
  }

  Widget _pill(String text, {IconData? icon, Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: MobileTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: MobileTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color ?? MobileTheme.textSecondary),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(color: color ?? MobileTheme.textBody, fontSize: 10.5, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? MobileTheme.accent : MobileTheme.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : MobileTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildFilterSection(
    String heading,
    List<_FilterOption> options,
    Set<String> selectedKeys,
  ) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: const TextStyle(color: MobileTheme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildFilterChip(
                label: 'All',
                active: selectedKeys.isEmpty,
                onTap: () => setState(() => selectedKeys.clear()),
              ),
              ...options.map((opt) => _buildFilterChip(
                    label: '${opt.label} (${opt.count})',
                    active: selectedKeys.contains(opt.key),
                    onTap: () => _toggleFilterKey(selectedKeys, opt.key),
                  )),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPanel(
    List<_FilterOption> qualityOpts,
    List<_FilterOption> languageOpts,
    List<_FilterOption> sourceOpts,
    int matchedCount,
  ) {
    final activeAxes = _activeFilterAxes;
    final hasAnyOptions = qualityOpts.isNotEmpty || languageOpts.isNotEmpty || sourceOpts.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Filter Streams',
                  style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
                ),
              ),
              if (activeAxes > 0)
                GestureDetector(
                  onTap: _resetFilters,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Text(
                      'Reset',
                      style: TextStyle(color: MobileTheme.accent, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: MobileTheme.borderSubtle),
        Expanded(
          child: hasAnyOptions
              ? SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFilterSection('Quality', qualityOpts, _selectedQualities),
                      _buildFilterSection('Language', languageOpts, _selectedLanguages),
                      _buildFilterSection('Source', sourceOpts, _selectedSources),
                    ],
                  ),
                )
              : const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'No filter metadata available for these streams.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12.5),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: SizedBox(
            height: 40,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: MobileTheme.accent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => setState(() => _filtersOpen = false),
              child: Text(
                'Show $matchedCount Stream${matchedCount == 1 ? '' : 's'}',
                style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ],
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
    final hasMoreBatches = widget.onScrapeMore != null &&
        (widget.currentBatch < widget.totalBatches || widget.isScrapingMore);
    final busy = widget.isRefreshing || widget.isScrapingMore;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => widget.onAutoSwitchChanged(!widget.autoSwitchEnabled),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: widget.autoSwitchEnabled
                        ? MobileTheme.accent.withValues(alpha: 0.14)
                        : MobileTheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: widget.autoSwitchEnabled ? MobileTheme.accent : MobileTheme.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.autoSwitchEnabled ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                        size: 13,
                        color: widget.autoSwitchEnabled ? MobileTheme.accent : MobileTheme.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Auto Fallback',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: widget.autoSwitchEnabled ? Colors.white : MobileTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (hasMoreBatches) ...[
                GestureDetector(
                  onTap: busy ? null : widget.onScrapeMore,
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: MobileTheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: MobileTheme.borderStrong),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.isScrapingMore)
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent),
                          )
                        else
                          const Icon(Icons.layers_outlined, size: 13, color: MobileTheme.accent),
                        const SizedBox(width: 5),
                        Text(
                          widget.isScrapingMore
                              ? 'Batch ${widget.currentBatch + 1}/${widget.totalBatches}…'
                              : 'Next (${widget.currentBatch + 1}/${widget.totalBatches})',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Stack(
                clipBehavior: Clip.none,
                children: [
                  GestureDetector(
                    onTap: () => setState(() => _filtersOpen = !_filtersOpen),
                    child: Container(
                      width: 34,
                      height: 32,
                      decoration: BoxDecoration(
                        color: (_filtersOpen || activeAxes > 0)
                            ? MobileTheme.accent.withValues(alpha: 0.16)
                            : MobileTheme.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (_filtersOpen || activeAxes > 0) ? MobileTheme.accent : MobileTheme.borderStrong,
                        ),
                      ),
                      child: Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: (_filtersOpen || activeAxes > 0) ? Colors.white : MobileTheme.textBody,
                      ),
                    ),
                  ),
                  if (activeAxes > 0)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: const BoxDecoration(color: MobileTheme.accent, shape: BoxShape.circle),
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
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Text(
            busy
                ? widget.statusMessage
                : '${activeAxes > 0 ? "${filtered.length} of ${widget.streams.length}" : "${widget.streams.length}"} streams${widget.totalBatches > 1 ? " · Batch ${widget.currentBatch}/${widget.totalBatches}" : ""}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: busy ? MobileTheme.accent : MobileTheme.textSecondary,
            ),
          ),
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: LinearProgressIndicator(
              backgroundColor: MobileTheme.surfaceElevated,
              color: MobileTheme.accent,
              minHeight: 2,
            ),
          ),
        const SizedBox(height: 4),
        Expanded(
          child: _filtersOpen
              ? _buildFilterPanel(qualityOpts, languageOpts, sourceOpts, filtered.length)
              : filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              busy ? widget.statusMessage : 'No streams match the active filters.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12.5),
                            ),
                            if (!busy && activeAxes > 0) ...[
                              const SizedBox(height: 10),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: MobileTheme.borderStrong),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                ),
                                onPressed: _resetFilters,
                                child: const Text('Reset Filters', style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final s = filtered[idx];
                    final isCurrent = s.url == widget.currentStreamUrl;
                    final isFailed = _isStreamFailed(s);
                    final qColor = isFailed ? MobileTheme.textMuted : _qualityColor(s.quality);
                    final isCopied = _copiedUrl == s.url;

                    return Opacity(
                      opacity: isFailed && !isCurrent ? 0.62 : 1.0,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () => widget.onSelectStream(s),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isCurrent ? MobileTheme.accent.withValues(alpha: 0.14) : MobileTheme.surface,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: isCurrent
                                  ? MobileTheme.accent
                                  : (isFailed ? MobileTheme.accent.withValues(alpha: 0.35) : MobileTheme.borderSubtle),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: qColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: qColor.withValues(alpha: 0.4)),
                                    ),
                                    child: Text(
                                      s.quality.isNotEmpty ? s.quality.toUpperCase() : 'STREAM',
                                      style: TextStyle(color: qColor, fontWeight: FontWeight.bold, fontSize: 11),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  if (s.provider.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        s.provider,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: MobileTheme.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  const Spacer(),
                                  if (isCurrent)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: MobileTheme.accent,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'Playing',
                                        style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                      ),
                                    )
                                  else
                                    GestureDetector(
                                      onTap: () => _copyUrl(s.url),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: MobileTheme.surfaceElevated,
                                          borderRadius: BorderRadius.circular(5),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              isCopied ? Icons.check_rounded : Icons.copy_rounded,
                                              size: 11,
                                              color: isCopied ? MobileTheme.accent : MobileTheme.textSecondary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              isCopied ? 'Copied' : 'Copy',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: isCopied ? MobileTheme.accent : MobileTheme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 4,
                                children: [
                                  if (isFailed)
                                    _pill(
                                      s.failureReason ?? 'Failed',
                                      icon: Icons.error_outline_rounded,
                                      color: MobileTheme.accentBright,
                                    ),
                                  if (s.formattedSize != null && s.formattedSize!.isNotEmpty)
                                    _pill(s.formattedSize!, icon: Icons.folder_zip_outlined),
                                  if (!isFailed && s.headroomRatio != null && s.headroomRatio! > 0)
                                    _pill(
                                      '${s.headroomRatio!.toStringAsFixed(1)}x',
                                      icon: Icons.speed_rounded,
                                      color: s.headroomRatio! >= 1.4 ? const Color(0xFF10B981) : MobileTheme.textBody,
                                    ),
                                  if (s.subtitles.isNotEmpty)
                                    _pill('${s.subtitles.length} subs', icon: Icons.subtitles_outlined),
                                  ...s.languages.take(3).map((l) => _pill(l)),
                                ],
                              ),
                              if (s.filename != null && s.filename!.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  s.filename!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: MobileTheme.textMuted, fontSize: 10.5),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class SubtitlesDrawerContent extends StatefulWidget {
  final List<SubtitleTrackInfo> subtitles;
  final SubtitleTrackInfo? selectedSubtitle;
  final bool isLoading;
  final double fontSize;
  final double delaySeconds;
  final VoidCallback onDisableSubtitles;
  final ValueChanged<SubtitleTrackInfo> onSelectSubtitle;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<double> onDelayChanged;

  const SubtitlesDrawerContent({
    super.key,
    required this.subtitles,
    required this.selectedSubtitle,
    required this.isLoading,
    required this.fontSize,
    required this.delaySeconds,
    required this.onDisableSubtitles,
    required this.onSelectSubtitle,
    required this.onFontSizeChanged,
    required this.onDelayChanged,
  });

  @override
  State<SubtitlesDrawerContent> createState() => _SubtitlesDrawerContentState();
}

class _SubtitlesDrawerContentState extends State<SubtitlesDrawerContent> {
  String _selectedLanguage = 'All';

  static const Map<String, String> _displayLangNames = {
    'en': 'English',
    'eng': 'English',
    'english': 'English',
    'ta': 'Tamil',
    'tam': 'Tamil',
    'tamil': 'Tamil',
    'hi': 'Hindi',
    'hin': 'Hindi',
    'hindi': 'Hindi',
    'te': 'Telugu',
    'tel': 'Telugu',
    'telugu': 'Telugu',
    'ml': 'Malayalam',
    'mal': 'Malayalam',
    'malayalam': 'Malayalam',
    'kn': 'Kannada',
    'kan': 'Kannada',
    'kannada': 'Kannada',
    'ja': 'Japanese',
    'jpn': 'Japanese',
    'japanese': 'Japanese',
    'ko': 'Korean',
    'kor': 'Korean',
    'korean': 'Korean',
    'es': 'Spanish',
    'spa': 'Spanish',
    'spanish': 'Spanish',
    'fr': 'French',
    'fre': 'French',
    'fra': 'French',
    'french': 'French',
    'de': 'German',
    'ger': 'German',
    'deu': 'German',
    'german': 'German',
    'ar': 'Arabic',
    'ara': 'Arabic',
    'arabic': 'Arabic',
    'pt': 'Portuguese',
    'por': 'Portuguese',
    'portuguese': 'Portuguese',
    'zh': 'Chinese',
    'chi': 'Chinese',
    'zho': 'Chinese',
    'chinese': 'Chinese',
    'id': 'Indonesian',
    'ind': 'Indonesian',
    'indonesian': 'Indonesian',
    'und': 'Unknown',
  };

  String _readableLang(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return 'Unknown';
    final lower = clean.toLowerCase();
    final primary = lower.split(RegExp(r'[-_\s(/]+')).first;
    final mapped = _displayLangNames[lower] ?? _displayLangNames[primary];
    if (mapped != null) return mapped;
    return clean.length <= 4 ? clean.toUpperCase() : clean[0].toUpperCase() + clean.substring(1);
  }

  bool _isSameTrack(SubtitleTrackInfo? a, SubtitleTrackInfo b) {
    if (a == null) return false;
    if (a.isExternal != b.isExternal || a.isFromStream != b.isFromStream) return false;
    if (a.isExternal) return a.url == b.url;
    if (a.id != null || b.id != null) return a.id == b.id;
    return a.name == b.name && a.language == b.language;
  }

  Widget _groupHeader(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(
        label,
        style: const TextStyle(
          color: MobileTheme.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _trackTile(SubtitleTrackInfo sub, String sourceLabel) {
    final active = _isSameTrack(widget.selectedSubtitle, sub);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => widget.onSelectSubtitle(sub),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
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
                    Text(
                      sub.name.isNotEmpty ? sub.name : _readableLang(sub.language),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: active ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_readableLang(sub.language)} · $sourceLabel',
                      style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (active) ...[
                const SizedBox(width: 8),
                const Icon(Icons.check_rounded, color: MobileTheme.accent, size: 17),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepperBtn(IconData icon, {VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 30,
        decoration: BoxDecoration(
          color: MobileTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: MobileTheme.borderSubtle),
        ),
        child: Icon(
          icon,
          size: 16,
          color: onTap != null ? Colors.white : MobileTheme.textMuted.withValues(alpha: 0.4),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final langCounts = <String, int>{};
    for (final s in widget.subtitles) {
      final lang = _readableLang(s.language);
      langCounts[lang] = (langCounts[lang] ?? 0) + 1;
    }
    final langKeys = ['All', ...langCounts.keys];
    if (!langKeys.contains(_selectedLanguage)) _selectedLanguage = 'All';

    final filtered = _selectedLanguage == 'All'
        ? widget.subtitles
        : widget.subtitles.where((s) => _readableLang(s.language) == _selectedLanguage).toList();

    final streamTracks = filtered.where((s) => s.isFromStream).toList();
    final embeddedTracks = filtered.where((s) => s.isEmbedded).toList();
    final openSubTracks = filtered.where((s) => s.isExternal && !s.isFromStream).toList();
    final isOff = widget.selectedSubtitle == null;

    final entries = <({String? header, SubtitleTrackInfo? track, String? source})>[
      if (streamTracks.isNotEmpty) ...[
        (header: 'Stream Subtitles (${streamTracks.length})', track: null, source: null),
        ...streamTracks.map((t) => (header: null, track: t, source: t.source ?? 'Stream')),
      ],
      if (embeddedTracks.isNotEmpty) ...[
        (header: 'Embedded Tracks (${embeddedTracks.length})', track: null, source: null),
        ...embeddedTracks.map((t) => (header: null, track: t, source: 'Embedded')),
      ],
      if (openSubTracks.isNotEmpty) ...[
        (header: 'OpenSubtitles (${openSubTracks.length})', track: null, source: null),
        ...openSubTracks.map((t) => (header: null, track: t, source: 'OpenSubtitles')),
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: widget.onDisableSubtitles,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: isOff ? MobileTheme.accent.withValues(alpha: 0.14) : MobileTheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: isOff ? MobileTheme.accent : MobileTheme.borderSubtle),
              ),
              child: Row(
                children: [
                  const Icon(Icons.subtitles_off_outlined, size: 17, color: MobileTheme.textBody),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Off (No Subtitles)',
                      style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (widget.isLoading)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent),
                      ),
                    ),
                  if (isOff) const Icon(Icons.check_rounded, color: MobileTheme.accent, size: 17),
                ],
              ),
            ),
          ),
        ),
        if (langKeys.length > 2) ...[
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: langKeys.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final lang = langKeys[idx];
                final active = _selectedLanguage == lang;
                final count = lang == 'All' ? widget.subtitles.length : langCounts[lang]!;
                return GestureDetector(
                  onTap: () => setState(() => _selectedLanguage = lang),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: active ? MobileTheme.accent : MobileTheme.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
                    ),
                    child: Text(
                      '$lang ($count)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: active ? Colors.white : MobileTheme.textSecondary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
        ],
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    widget.isLoading ? 'Loading subtitles…' : 'No subtitles found.',
                    style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12.5),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  itemCount: entries.length,
                  itemBuilder: (_, idx) {
                    final entry = entries[idx];
                    if (entry.header != null) return _groupHeader(entry.header!);
                    return _trackTile(entry.track!, entry.source!);
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: const BoxDecoration(
            color: MobileTheme.background,
            border: Border(top: BorderSide(color: MobileTheme.borderSubtle)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('Size', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  _stepperBtn(
                    Icons.remove_rounded,
                    onTap: widget.fontSize > 14.0
                        ? () => widget.onFontSizeChanged((widget.fontSize - 2.0).clamp(14.0, 48.0))
                        : null,
                  ),
                  SizedBox(
                    width: 58,
                    child: Text(
                      '${widget.fontSize.toInt()} px',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  _stepperBtn(
                    Icons.add_rounded,
                    onTap: widget.fontSize < 48.0
                        ? () => widget.onFontSizeChanged((widget.fontSize + 2.0).clamp(14.0, 48.0))
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Sync', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  _stepperBtn(
                    Icons.remove_rounded,
                    onTap: widget.delaySeconds > -10.0
                        ? () {
                            final next = double.parse((widget.delaySeconds - 0.5).clamp(-10.0, 10.0).toStringAsFixed(1));
                            widget.onDelayChanged(next);
                          }
                        : null,
                  ),
                  GestureDetector(
                    onTap: widget.delaySeconds != 0.0 ? () => widget.onDelayChanged(0.0) : null,
                    child: SizedBox(
                      width: 58,
                      child: Text(
                        '${widget.delaySeconds > 0 ? "+" : ""}${widget.delaySeconds.toStringAsFixed(1)}s',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: widget.delaySeconds != 0.0 ? MobileTheme.accent : Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  _stepperBtn(
                    Icons.add_rounded,
                    onTap: widget.delaySeconds < 10.0
                        ? () {
                            final next = double.parse((widget.delaySeconds + 0.5).clamp(-10.0, 10.0).toStringAsFixed(1));
                            widget.onDelayChanged(next);
                          }
                        : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AudioDrawerContent extends StatelessWidget {
  final List<AudioTrack> tracks;
  final String selectedTrackId;
  final ValueChanged<AudioTrack> onSelectTrack;

  const AudioDrawerContent({
    super.key,
    required this.tracks,
    required this.selectedTrackId,
    required this.onSelectTrack,
  });

  String _trackTitle(AudioTrack t) {
    if (t.id == 'auto') return 'Auto (Default)';
    if (t.id == 'no') return 'Mute (No Audio)';
    if (t.title != null && t.title!.trim().isNotEmpty) return t.title!.trim();
    if (t.language != null && t.language!.trim().isNotEmpty) return t.language!.trim().toUpperCase();
    return 'Audio Track ${t.id}';
  }

  String _trackSubtitle(AudioTrack t) {
    if (t.id == 'auto') return 'Let player choose best track';
    if (t.id == 'no') return 'Disable audio output';
    final parts = <String>[];
    if (t.language != null && t.language!.trim().isNotEmpty) parts.add(t.language!.trim().toUpperCase());
    if (t.codec != null && t.codec!.trim().isNotEmpty) parts.add(t.codec!.trim().toUpperCase());
    if (t.channels != null && t.channels!.trim().isNotEmpty) parts.add('${t.channels} ch');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [
      ...tracks.where((t) => t.id == 'auto'),
      ...tracks.where((t) => t.id != 'auto' && t.id != 'no'),
      ...tracks.where((t) => t.id == 'no'),
    ];

    if (sorted.isEmpty) {
      return const Center(
        child: Text('No audio tracks exposed by stream.', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12.5)),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: sorted.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final t = sorted[idx];
        final active = t.id == selectedTrackId;
        final subtitle = _trackSubtitle(t);

        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onSelectTrack(t),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: active ? MobileTheme.accent.withValues(alpha: 0.14) : MobileTheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
            ),
            child: Row(
              children: [
                Icon(
                  t.id == 'no' ? Icons.volume_off_rounded : Icons.audiotrack_rounded,
                  size: 18,
                  color: active ? MobileTheme.accent : MobileTheme.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _trackTitle(t),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: active ? FontWeight.bold : FontWeight.w500,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11),
                        ),
                      ],
                    ],
                  ),
                ),
                if (active) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.check_rounded, color: MobileTheme.accent, size: 17),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class EpisodesDrawerContent extends StatelessWidget {
  final List<SeasonSummary> seasons;
  final int selectedSeasonNum;
  final TvSeason? seasonData;
  final bool isLoading;
  final int? currentSeason;
  final int? currentEpisode;
  final Map<String, EpisodeProgressRecord> episodeProgress;
  final ValueChanged<int> onSeasonChanged;
  final ValueChanged<TvEpisode> onSelectEpisode;

  const EpisodesDrawerContent({
    super.key,
    required this.seasons,
    required this.selectedSeasonNum,
    required this.seasonData,
    required this.isLoading,
    required this.currentSeason,
    required this.currentEpisode,
    required this.episodeProgress,
    required this.onSeasonChanged,
    required this.onSelectEpisode,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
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
                  value: seasons.any((s) => s.seasonNumber == selectedSeasonNum)
                      ? selectedSeasonNum
                      : seasons.first.seasonNumber,
                  isExpanded: true,
                  dropdownColor: MobileTheme.surfaceElevated,
                  style: const TextStyle(
                    fontFamily: MobileTheme.fontFamily,
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  items: seasons
                      .map((s) => DropdownMenuItem(
                            value: s.seasonNumber,
                            child: Text(s.name.isNotEmpty ? s.name : 'Season ${s.seasonNumber}', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) onSeasonChanged(val);
                  },
                ),
              ),
            ),
          ),
        Expanded(
          child: isLoading
              ? const Center(child: CircularProgressIndicator(color: MobileTheme.accent))
              : seasonData == null || seasonData!.episodes.isEmpty
                  ? const Center(
                      child: Text('No episodes available', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 13)),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: seasonData!.episodes.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final ep = seasonData!.episodes[idx];
                        final active = currentSeason == selectedSeasonNum && currentEpisode == ep.episodeNumber;
                        final prog = episodeProgress['$selectedSeasonNum:${ep.episodeNumber}'];
                        final watched = prog?.isCompleted == true;
                        final ratio = (!watched && prog != null && prog.durationMs > 0)
                            ? (prog.positionMs / prog.durationMs).clamp(0.0, 1.0)
                            : 0.0;

                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: ep.isUpcoming ? null : () => onSelectEpisode(ep),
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
    );
  }
}
