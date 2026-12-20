import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';

class SubtitlePickerResult {
  final bool isOff;
  final SubtitleTrackInfo? track;

  const SubtitlePickerResult._({this.isOff = false, this.track});

  factory SubtitlePickerResult.off() => const SubtitlePickerResult._(isOff: true);
  factory SubtitlePickerResult.selected(SubtitleTrackInfo track) => SubtitlePickerResult._(track: track);
}

class SubtitlePickerSheet extends StatefulWidget {
  final List<SubtitleTrackInfo> subtitles;
  final SubtitleTrackInfo? selectedSubtitle;
  final bool isLoading;
  final double initialFontSize;
  final double initialDelaySeconds;
  final ValueChanged<double>? onFontSizeChanged;
  final ValueChanged<double>? onDelayChanged;

  const SubtitlePickerSheet({
    super.key,
    required this.subtitles,
    this.selectedSubtitle,
    this.isLoading = false,
    this.initialFontSize = 24.0,
    this.initialDelaySeconds = 0.0,
    this.onFontSizeChanged,
    this.onDelayChanged,
  });

  static Future<SubtitlePickerResult?> show({
    required BuildContext context,
    required List<SubtitleTrackInfo> subtitles,
    SubtitleTrackInfo? selectedSubtitle,
    bool isLoading = false,
    double initialFontSize = 24.0,
    double initialDelaySeconds = 0.0,
    ValueChanged<double>? onFontSizeChanged,
    ValueChanged<double>? onDelayChanged,
  }) {
    return showModalBottomSheet<SubtitlePickerResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (context) => SubtitlePickerSheet(
        subtitles: subtitles,
        selectedSubtitle: selectedSubtitle,
        isLoading: isLoading,
        initialFontSize: initialFontSize,
        initialDelaySeconds: initialDelaySeconds,
        onFontSizeChanged: onFontSizeChanged,
        onDelayChanged: onDelayChanged,
      ),
    );
  }

  @override
  State<SubtitlePickerSheet> createState() => _SubtitlePickerSheetState();
}

class _SubtitlePickerSheetState extends State<SubtitlePickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  late double _fontSize;
  late double _delay;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _fontSize = widget.initialFontSize;
    _delay = widget.initialDelaySeconds;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _sourceLabel(SubtitleTrackInfo sub) {
    if (sub.isFromStream) return sub.source!;
    if (sub.isExternal) return 'OpenSubtitles';
    return 'Embedded';
  }

  bool _isSameTrack(SubtitleTrackInfo? a, SubtitleTrackInfo b) {
    if (a == null) return false;
    if (a.url.isNotEmpty && b.url.isNotEmpty) return a.url == b.url;
    if (a.id != null && b.id != null) return a.id == b.id;
    return a.name == b.name && a.language == b.language;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.subtitles.where((s) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return s.name.toLowerCase().contains(q) || s.language.toLowerCase().contains(q);
    }).toList();

    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: isLandscape
              ? MediaQuery.of(context).size.height * 0.94
              : MediaQuery.of(context).size.height * 0.84,
        ),
        decoration: const BoxDecoration(
          color: MobileTheme.rail,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(top: BorderSide(color: MobileTheme.borderSubtle)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: MobileTheme.borderStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Icon(Icons.subtitles_rounded, color: MobileTheme.accent, size: 20),
                  const SizedBox(width: 10),
                  const Text(
                    'Subtitles & Timing',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const Spacer(),
                  if (widget.isLoading)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: MobileTheme.textSecondary, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(color: MobileTheme.borderSubtle, height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                style: const TextStyle(fontSize: 13.5, color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Filter by language or release…',
                  hintStyle: const TextStyle(color: MobileTheme.textMuted, fontSize: 13),
                  prefixIcon: const Icon(Icons.search_rounded, color: MobileTheme.textMuted, size: 18),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, color: MobileTheme.textSecondary, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: MobileTheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: MobileTheme.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: MobileTheme.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: MobileTheme.accent),
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                shrinkWrap: true,
                physics: const BouncingScrollPhysics(),
                children: [
                  Material(
                    color: widget.selectedSubtitle == null ? MobileTheme.surfaceElevated : MobileTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.subtitles_off_outlined, color: MobileTheme.textSecondary, size: 20),
                      title: const Text('Off (No Subtitles)', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                      trailing: widget.selectedSubtitle == null
                          ? const Icon(Icons.check_rounded, color: MobileTheme.accent, size: 18)
                          : null,
                      onTap: () => Navigator.pop(context, SubtitlePickerResult.off()),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...filtered.map((sub) {
                    final isSelected = _isSameTrack(widget.selectedSubtitle, sub);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Material(
                        color: isSelected
                            ? MobileTheme.accent.withValues(alpha: 0.14)
                            : MobileTheme.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: isSelected ? MobileTheme.accent : MobileTheme.borderSubtle),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            sub.isExternal ? Icons.cloud_download_outlined : Icons.subtitles_rounded,
                            size: 20,
                            color: isSelected ? MobileTheme.accent : MobileTheme.textSecondary,
                          ),
                          title: Text(
                            sub.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              fontSize: 13.5,
                            ),
                          ),
                          subtitle: Text(
                            '${sub.language.toUpperCase()} · ${_sourceLabel(sub)}',
                            style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11),
                          ),
                          trailing: isSelected
                              ? const Icon(Icons.check_rounded, color: MobileTheme.accent, size: 18)
                              : null,
                          onTap: () => Navigator.pop(context, SubtitlePickerResult.selected(sub)),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                isLandscape ? 8 : 12,
                16,
                isLandscape ? 8 : (12 + MediaQuery.of(context).viewPadding.bottom),
              ),
              decoration: const BoxDecoration(
                color: MobileTheme.background,
                border: Border(top: BorderSide(color: MobileTheme.borderSubtle)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Subtitle Size', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12)),
                      Text('${_fontSize.toInt()} px', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                    ],
                  ),
                  SizedBox(
                    height: isLandscape ? 28 : 34,
                    child: Slider(
                      value: _fontSize,
                      min: 16.0,
                      max: 48.0,
                      activeColor: MobileTheme.accent,
                      inactiveColor: MobileTheme.surfaceElevated,
                      onChanged: (val) {
                        setState(() => _fontSize = val);
                        widget.onFontSizeChanged?.call(val);
                      },
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Sync Offset', style: TextStyle(color: MobileTheme.textSecondary, fontSize: 12)),
                      Text(
                        '${_delay >= 0 ? "+" : ""}${_delay.toStringAsFixed(1)}s',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: isLandscape ? 28 : 34,
                    child: Slider(
                      value: _delay,
                      min: -10.0,
                      max: 10.0,
                      divisions: 40,
                      activeColor: MobileTheme.accent,
                      inactiveColor: MobileTheme.surfaceElevated,
                      onChanged: (val) {
                        setState(() => _delay = val);
                        widget.onDelayChanged?.call(val);
                      },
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
}
