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
  String? _selectedLanguage;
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
      _selectedLanguage = null;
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
          if (streams.isEmpty) {
            _statusMessage = 'No active streams found.';
          }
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
    return _streamSources.where((s) {
      if (_selectedQuality != null && _selectedQuality != 'All') {
        if (!s.quality.toLowerCase().contains(_selectedQuality!.toLowerCase())) {
          return false;
        }
      }
      if (_selectedLanguage != null && _selectedLanguage != 'All') {
        if (!s.languages.any((l) => l.toLowerCase() == _selectedLanguage!.toLowerCase())) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Color _getQualityColor(String q) {
    final lower = q.toLowerCase();
    if (lower.contains('4k') || lower.contains('uhd')) return const Color(0xFFF59E0B);
    if (lower.contains('1080') || lower.contains('fhd')) return const Color(0xFF3B82F6);
    if (lower.contains('720') || lower.contains('hd')) return const Color(0xFF10B981);
    return Colors.white70;
  }

  Widget _buildMetaPill({required IconData icon, required String label, Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color ?? Colors.white70),
          const SizedBox(width: 3.5),
          Text(
            label,
            style: TextStyle(
              color: color ?? Colors.white70,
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
      color: MobileTheme.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.pop(context, stream),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
              width: 1,
            ),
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
                      color: qColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: qColor.withValues(alpha: 0.4), width: 1),
                    ),
                    child: Text(
                      stream.quality.toUpperCase(),
                      style: TextStyle(
                        color: qColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (stream.formattedSize != null && stream.formattedSize!.isNotEmpty) ...[
                    _buildMetaPill(
                      icon: Icons.folder_zip_outlined,
                      label: stream.formattedSize!,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (stream.provider.isNotEmpty) ...[
                    _buildMetaPill(
                      icon: Icons.dns_outlined,
                      label: stream.provider,
                    ),
                    const SizedBox(width: 6),
                  ],
                  const Spacer(),
                  const Icon(
                    Icons.play_circle_filled_rounded,
                    color: MobileTheme.accent,
                    size: 28,
                  ),
                ],
              ),
              if (stream.languages.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Icon(Icons.audiotrack_rounded, size: 13, color: Colors.white54),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: stream.languages.map((lang) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              lang,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          );
                        }).toList(),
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
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 11,
                  ),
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
        color: MobileTheme.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // Title Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isLoading
                            ? _statusMessage
                            : '${_streamSources.length} streams discovered',
                        style: TextStyle(
                          color: _isLoading ? MobileTheme.accent : Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                  onPressed: _fetchStreams,
                  tooltip: 'Rescrape',
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(
                backgroundColor: Colors.white12,
                color: MobileTheme.accent,
                minHeight: 2,
              ),
            ),
          // Quality Filter Chips
          if (_streamSources.isNotEmpty && availableQualities.length > 2)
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
                    label: Text(q, style: const TextStyle(fontSize: 11)),
                    selected: isSelected,
                    selectedColor: MobileTheme.accent,
                    backgroundColor: MobileTheme.surfaceElevated,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    side: BorderSide.none,
                    onSelected: (selected) {
                      setState(() => _selectedQuality = q == 'All' ? null : q);
                    },
                  );
                },
              ),
            ),
          const SizedBox(height: 8),
          // Stream Cards List
          Flexible(
            child: _filteredStreams.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        _isLoading ? _statusMessage : 'No streams found matching criteria.',
                        style: const TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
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
