import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';

class StreamSelectorBottomSheet extends StatefulWidget {
  final MovieSummary movie;
  final String? title;
  final String mediaType;
  final int? season;
  final int? episode;
  final List<StreamSource>? initialStreams;

  const StreamSelectorBottomSheet({
    super.key,
    required this.movie,
    this.title,
    this.mediaType = 'movie',
    this.season,
    this.episode,
    this.initialStreams,
  });

  static Future<StreamSource?> show({
    required BuildContext context,
    required MovieSummary movie,
    String? title,
    String mediaType = 'movie',
    int? season,
    int? episode,
    List<StreamSource>? initialStreams,
  }) {
    return showModalBottomSheet<StreamSource>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => StreamSelectorBottomSheet(
        movie: movie,
        title: title,
        mediaType: mediaType,
        season: season,
        episode: episode,
        initialStreams: initialStreams,
      ),
    );
  }

  @override
  State<StreamSelectorBottomSheet> createState() => _StreamSelectorBottomSheetState();
}

class _StreamSelectorBottomSheetState extends State<StreamSelectorBottomSheet> {
  List<StreamSource> _streamSources = [];
  bool _isLoading = true;
  String _statusMessage = 'Connecting to scrapers...';
  String? _selectedQuality;
  SourceOrchestrator? _orchestrator;

  @override
  void initState() {
    super.initState();
    if (widget.initialStreams != null && widget.initialStreams!.isNotEmpty) {
      _streamSources = widget.initialStreams!;
      _isLoading = false;
    } else {
      _fetchStreams();
    }
  }

  @override
  void dispose() {
    _orchestrator?.cancel();
    super.dispose();
  }

  Future<void> _fetchStreams() async {
    setState(() {
      _isLoading = true;
      _statusMessage = 'Connecting to scrapers...';
      _selectedQuality = null;
    });

    try {
      final orchestrator = await SourceOrchestrator.createRemoteOrchestrator();
      _orchestrator = orchestrator;

      final target = MediaScrapeTarget(
        imdbId: widget.movie.imdbId,
        title: widget.title ?? widget.movie.title,
        mediaType: widget.mediaType,
        season: widget.season,
        episode: widget.episode,
        genres: widget.movie.genres.map((g) => g.name).toList(),
        originalLanguage: widget.movie.originalLanguage,
      );

      final streams = await orchestrator.scrapeWithBackendFallback(
        target: target,
        onProgress: (status) {
          if (mounted) setState(() => _statusMessage = status);
        },
      );

      if (mounted) {
        setState(() {
          _streamSources = streams;
          _isLoading = false;
          if (streams.isEmpty) _statusMessage = 'No active streams found.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = 'Scraping failed: $e';
        });
      }
    }
  }

  List<StreamSource> get _filteredStreams {
    if (_selectedQuality == null || _selectedQuality == 'All') return _streamSources;
    return _streamSources
        .where((s) => s.quality.toLowerCase().contains(_selectedQuality!.toLowerCase()))
        .toList();
  }

  Color _getQualityColor(String q) {
    final lower = q.toLowerCase();
    if (lower.contains('4k') || lower.contains('uhd')) return const Color(0xFFF59E0B);
    if (lower.contains('1080') || lower.contains('fhd')) return const Color(0xFF3B82F6);
    if (lower.contains('720') || lower.contains('hd')) return const Color(0xFF10B981);
    return MobileTheme.textSecondary;
  }

  Widget _buildMetaPill({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: MobileTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: MobileTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: MobileTheme.textSecondary),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: MobileTheme.textBody,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamCard(StreamSource stream) {
    final qColor = _getQualityColor(stream.quality);

    return Material(
      color: MobileTheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.pop(context, stream),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: MobileTheme.borderSubtle),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: qColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: qColor.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      stream.quality.isNotEmpty ? stream.quality.toUpperCase() : 'STREAM',
                      style: TextStyle(color: qColor, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (stream.formattedSize != null && stream.formattedSize!.isNotEmpty) ...[
                    _buildMetaPill(icon: Icons.folder_zip_outlined, label: stream.formattedSize!),
                    const SizedBox(width: 6),
                  ],
                  if (stream.provider.isNotEmpty) ...[
                    _buildMetaPill(icon: Icons.dns_outlined, label: stream.provider),
                    const SizedBox(width: 6),
                  ],
                  if (stream.subtitles.isNotEmpty)
                    _buildMetaPill(icon: Icons.subtitles_outlined, label: '${stream.subtitles.length}'),
                  const Spacer(),
                  const Icon(Icons.play_circle_filled_rounded, color: MobileTheme.accent, size: 28),
                ],
              ),
              if (stream.languages.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.audiotrack_rounded, size: 13, color: MobileTheme.textSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: stream.languages
                            .map((lang) => Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: MobileTheme.surfaceElevated,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    lang,
                                    style: const TextStyle(
                                      color: MobileTheme.textPrimary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ],
              if (stream.filename != null && stream.filename!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  stream.filename!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: MobileTheme.textMuted, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final availableQualities = [
      'All',
      ..._streamSources.map((s) => s.quality).where((q) => q.isNotEmpty).toSet(),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: MobileTheme.rail,
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: MobileTheme.borderSubtle)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: MobileTheme.borderStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title ?? widget.movie.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: MobileTheme.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isLoading ? _statusMessage : '${_streamSources.length} streams available',
                        style: TextStyle(
                          color: _isLoading ? MobileTheme.accent : MobileTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: MobileTheme.textBody),
                  onPressed: _fetchStreams,
                  tooltip: 'Refresh streams',
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: MobileTheme.textBody),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(
                backgroundColor: MobileTheme.surfaceElevated,
                color: MobileTheme.accent,
                minHeight: 2,
              ),
            ),
          if (_streamSources.isNotEmpty && availableQualities.length > 2) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: availableQualities.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final q = availableQualities[index];
                  final isSelected = (_selectedQuality == null && q == 'All') || _selectedQuality == q;
                  return ChoiceChip(
                    label: Text(q, style: const TextStyle(fontSize: 11.5)),
                    selected: isSelected,
                    selectedColor: MobileTheme.accent,
                    backgroundColor: MobileTheme.surface,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : MobileTheme.textSecondary,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    side: BorderSide(color: isSelected ? MobileTheme.accent : MobileTheme.borderSubtle),
                    onSelected: (_) => setState(() => _selectedQuality = q == 'All' ? null : q),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 8),
          Flexible(
            child: _filteredStreams.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                    child: Text(
                      _isLoading ? _statusMessage : 'No streams found matching criteria.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 13),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    itemCount: _filteredStreams.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _buildStreamCard(_filteredStreams[index]),
                  ),
          ),
        ],
      ),
    );
  }
}
