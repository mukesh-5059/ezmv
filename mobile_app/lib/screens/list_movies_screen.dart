import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/filter_bottom_sheet.dart';
import '../widgets/movie_grid.dart';

class ListMoviesScreen extends StatefulWidget {
  final TraktList list;

  const ListMoviesScreen({super.key, required this.list});

  @override
  State<ListMoviesScreen> createState() => _ListMoviesScreenState();
}

class _ListMoviesScreenState extends State<ListMoviesScreen> {
  bool _isStarred = false;
  bool _isDescExpanded = false;
  List<Genre> _genres = [];
  Set<String> _watchedKeys = const {};

  String _mediaType = 'all';
  String _genre = '';
  String _sortBy = 'rank';
  int _reloadTick = 0;

  @override
  void initState() {
    super.initState();
    _refreshWatchedKeys();
    StorageService.instance.isListStarred(widget.list.id).then((v) {
      if (mounted) setState(() => _isStarred = v);
    });
    ApiClient.instance.getGenres().then((list) {
      if (mounted) setState(() => _genres = list);
    }).catchError((_) {});
  }

  Future<void> _refreshWatchedKeys() async {
    final keys = await StorageService.instance.getWatchedKeys();
    if (mounted) setState(() => _watchedKeys = keys);
  }

  int get _activeFilterCount =>
      (_mediaType != 'all' ? 1 : 0) + (_genre.isNotEmpty ? 1 : 0) + (_sortBy != 'rank' ? 1 : 0);

  void _resetFilters() {
    setState(() {
      _mediaType = 'all';
      _genre = '';
      _sortBy = 'rank';
      _reloadTick++;
    });
  }

  Future<void> _toggleStar() async {
    final starred = await StorageService.instance.toggleStarredList(widget.list);
    if (mounted) {
      setState(() => _isStarred = starred);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(starred ? 'Added to Starred Lists' : 'Removed from Starred Lists'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _openFilterSheet() {
    FilterBottomSheet.show(
      context: context,
      hasActiveFilters: _activeFilterCount > 0,
      onReset: _resetFilters,
      builder: (ctx, close) => [
        StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StyledDropdownField<String>(
                  label: 'Media Type',
                  value: _mediaType,
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Types')),
                    DropdownMenuItem(value: 'movie', child: Text('Movies')),
                    DropdownMenuItem(value: 'tv', child: Text('TV Shows')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setSheetState(() {});
                    setState(() {
                      _mediaType = v;
                      _reloadTick++;
                    });
                  },
                ),
                const SizedBox(height: 12),
                StyledDropdownField<String>(
                  label: 'Genre',
                  value: _genre,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('All Genres')),
                    ..._genres.map((g) => DropdownMenuItem(value: g.slug, child: Text(g.name))),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setSheetState(() {});
                    setState(() {
                      _genre = v;
                      _reloadTick++;
                    });
                  },
                ),
                const SizedBox(height: 12),
                StyledDropdownField<String>(
                  label: 'Sort By',
                  value: _sortBy,
                  items: const [
                    DropdownMenuItem(value: 'rank', child: Text('List Order')),
                    DropdownMenuItem(value: 'popularity', child: Text('Popular')),
                    DropdownMenuItem(value: 'released', child: Text('Newest')),
                    DropdownMenuItem(value: 'title', child: Text('Title')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setSheetState(() {});
                    setState(() {
                      _sortBy = v;
                      _reloadTick++;
                    });
                  },
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _inlineSelect<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: MobileTheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: MobileTheme.borderStrong),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          dropdownColor: MobileTheme.surfaceElevated,
          style: const TextStyle(fontFamily: MobileTheme.fontFamily, fontSize: 13, color: Colors.white),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MobileBreakpoints.isTablet(context);

    return Scaffold(
      backgroundColor: MobileTheme.background,
      appBar: AppBar(
        title: Text(widget.list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (!isTablet)
            IconButton(
              icon: Icon(
                Icons.tune_rounded,
                color: _activeFilterCount > 0 ? MobileTheme.accent : MobileTheme.textBody,
              ),
              tooltip: 'Filters',
              onPressed: _openFilterSheet,
            ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: _isStarred ? MobileTheme.accent : MobileTheme.textBody,
                backgroundColor: _isStarred ? MobileTheme.accent.withValues(alpha: 0.14) : MobileTheme.surface,
                side: BorderSide(color: _isStarred ? MobileTheme.accent : MobileTheme.borderStrong),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: _toggleStar,
              icon: Icon(_isStarred ? Icons.star_rounded : Icons.star_outline_rounded, size: 16),
              label: Text(_isStarred ? 'Starred' : 'Star', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (isTablet)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _inlineSelect<String>(
                      value: _mediaType,
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All Types')),
                        DropdownMenuItem(value: 'movie', child: Text('Movies')),
                        DropdownMenuItem(value: 'tv', child: Text('TV Shows')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() { _mediaType = v; _reloadTick++; });
                      },
                    ),
                    _inlineSelect<String>(
                      value: _genre,
                      items: [
                        const DropdownMenuItem(value: '', child: Text('All Genres')),
                        ..._genres.map((g) => DropdownMenuItem(value: g.slug, child: Text(g.name))),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() { _genre = v; _reloadTick++; });
                      },
                    ),
                    _inlineSelect<String>(
                      value: _sortBy,
                      items: const [
                        DropdownMenuItem(value: 'rank', child: Text('List Order')),
                        DropdownMenuItem(value: 'popularity', child: Text('Popular')),
                        DropdownMenuItem(value: 'released', child: Text('Newest')),
                        DropdownMenuItem(value: 'title', child: Text('Title')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() { _sortBy = v; _reloadTick++; });
                      },
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: MovieGrid(
              key: ValueKey('list-${widget.list.id}-$_reloadTick'),
              showFilters: false,
              watchedKeys: _watchedKeys,
              onDetailsClosed: _refreshWatchedKeys,
              header: _buildListHeader(isTablet),
              emptyMessage: 'No matching titles in this list.',
              onFetchPage: (page, {genreId, year}) async {
                final res = await ApiClient.instance.getListItems(
                  widget.list.id,
                  page: page,
                  type: _mediaType,
                  genre: _genre.isEmpty ? null : _genre,
                  sortBy: _sortBy,
                );
                return res.items;
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget? _buildListHeader(bool isTablet) {
    if (widget.list.userName.isEmpty && widget.list.description.trim().isEmpty) return null;
    final hPad = isTablet ? 24.0 : 14.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 8),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: MobileTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: MobileTheme.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.list.userName.isNotEmpty)
              Text(
                'Curated by ${widget.list.userName} · ${widget.list.itemCount} titles',
                style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12),
              ),
            if (widget.list.description.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => setState(() => _isDescExpanded = !_isDescExpanded),
                child: Text(
                  widget.list.description.trim(),
                  maxLines: _isDescExpanded ? null : 2,
                  overflow: _isDescExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: const TextStyle(color: MobileTheme.textBody, fontSize: 12.5, height: 1.4),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
