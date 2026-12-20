import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/filter_bottom_sheet.dart';
import '../widgets/movie_grid.dart';

class LaneGridScreen extends StatefulWidget {
  final String dashboardId;
  final String laneId;
  final String laneTitle;
  final List<MovieSummary> initialMovies;

  const LaneGridScreen({
    super.key,
    required this.dashboardId,
    required this.laneId,
    required this.laneTitle,
    this.initialMovies = const [],
  });

  @override
  State<LaneGridScreen> createState() => _LaneGridScreenState();
}

class _LaneGridScreenState extends State<LaneGridScreen> {
  String _mediaType = 'all';
  String _genre = '';
  String _sortBy = 'popular';
  List<Genre> _genres = [];
  int _reloadTick = 0;

  @override
  void initState() {
    super.initState();
    ApiClient.instance.getGenres().then((list) {
      if (mounted) setState(() => _genres = list);
    }).catchError((_) {});
  }

  int get _activeFilterCount =>
      (_mediaType != 'all' ? 1 : 0) + (_genre.isNotEmpty ? 1 : 0) + (_sortBy != 'popular' ? 1 : 0);

  void _resetFilters() {
    setState(() {
      _mediaType = 'all';
      _genre = '';
      _sortBy = 'popular';
      _reloadTick++;
    });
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
                const SizedBox(height: 14),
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
                const SizedBox(height: 14),
                StyledDropdownField<String>(
                  label: 'Sort By',
                  value: _sortBy,
                  items: const [
                    DropdownMenuItem(value: 'popular', child: Text('Popular')),
                    DropdownMenuItem(value: 'top_rated', child: Text('Top Rated')),
                    DropdownMenuItem(value: 'newest', child: Text('Newest')),
                    DropdownMenuItem(value: 'oldest', child: Text('Oldest')),
                    DropdownMenuItem(value: 'title', child: Text('Title A–Z')),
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

  Widget _inlineFilterSelect<T>({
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
    final useInitial = _activeFilterCount == 0 && widget.initialMovies.isNotEmpty;

    return Scaffold(
      backgroundColor: MobileTheme.background,
      appBar: AppBar(
        title: Text(widget.laneTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (!isTablet)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: _activeFilterCount > 0 ? MobileTheme.accent.withValues(alpha: 0.15) : MobileTheme.surface,
                  side: BorderSide(color: _activeFilterCount > 0 ? MobileTheme.accent : MobileTheme.borderStrong),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _openFilterSheet,
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: Text(
                  _activeFilterCount > 0 ? 'Filters ($_activeFilterCount)' : 'Filters',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (isTablet)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _inlineFilterSelect<String>(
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
                  _inlineFilterSelect<String>(
                    value: _genre,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All Genres')),
                      ..._genres.map((g) => DropdownMenuItem(value: g.slug, child: Text(g.name))),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() { _genre = v; _reloadTick++; });
                    },
                  ),
                  _inlineFilterSelect<String>(
                    value: _sortBy,
                    items: const [
                      DropdownMenuItem(value: 'popular', child: Text('Popular')),
                      DropdownMenuItem(value: 'top_rated', child: Text('Top Rated')),
                      DropdownMenuItem(value: 'newest', child: Text('Newest')),
                      DropdownMenuItem(value: 'oldest', child: Text('Oldest')),
                      DropdownMenuItem(value: 'title', child: Text('Title A–Z')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() { _sortBy = v; _reloadTick++; });
                    },
                  ),
                ],
              ),
            ),
          Expanded(
            child: MovieGrid(
              key: ValueKey('lane-${widget.laneId}-$_reloadTick'),
              showFilters: false,
              initialMovies: useInitial ? widget.initialMovies : null,
              onFetchPage: (page, {genreId, year}) async {
                final lane = await ApiClient.instance.getLane(
                  widget.dashboardId,
                  widget.laneId,
                  page: page,
                  type: _mediaType,
                  genre: _genre.isEmpty ? null : _genre,
                  sortBy: _sortBy,
                );
                return lane.items;
              },
            ),
          ),
        ],
      ),
    );
  }
}
