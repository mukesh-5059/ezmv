import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/filter_bottom_sheet.dart';
import '../widgets/movie_grid.dart';
import 'list_movies_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isTitlesMode = true;
  String _submittedQuery = '';
  List<String> _history = [];
  List<Genre> _genres = [];

  String _mediaType = 'all';
  String _genre = '';
  int? _year;
  double? _minRating;

  List<MovieSummary> _movies = [];
  List<TraktList> _lists = [];
  int _page = 1;
  bool _hasMore = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _init();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    final hist = prefs.getStringList('mobile_search_history') ?? [];
    if (mounted) setState(() => _history = hist);

    ApiClient.instance.getGenres().then((list) {
      if (mounted) setState(() => _genres = list);
    }).catchError((_) {});

    await _runSearch(page: 1, append: false);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 350) {
      if (!_isLoading && !_isLoadingMore && _hasMore) {
        _runSearch(page: _page + 1, append: true);
      }
    }
  }

  int get _activeFilterCount =>
      (_mediaType != 'all' ? 1 : 0) +
      (_genre.isNotEmpty ? 1 : 0) +
      (_year != null ? 1 : 0) +
      (_minRating != null ? 1 : 0);

  Future<void> _runSearch({required int page, required bool append}) async {
    setState(() {
      if (append) {
        _isLoadingMore = true;
      } else {
        _isLoading = true;
        _error = null;
      }
    });

    try {
      if (_isTitlesMode) {
        final res = await ApiClient.instance.search(
          _submittedQuery,
          page: page,
          type: _mediaType,
          genre: _genre.isEmpty ? null : _genre,
          year: _year,
          minRating: _minRating,
        );
        if (!mounted) return;
        setState(() {
          _movies = append ? [..._movies, ...res.items] : res.items;
          _page = res.page;
          _hasMore = res.hasMore;
        });
      } else {
        final res = _submittedQuery.trim().isNotEmpty
            ? await ApiClient.instance.searchLists(_submittedQuery, page: page)
            : await ApiClient.instance.getPopularLists(page: page);
        if (!mounted) return;
        setState(() {
          _lists = append ? [..._lists, ...res.items] : res.items;
          _page = res.page;
          _hasMore = res.hasMore;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _submitQuery(String raw) async {
    final clean = raw.trim();
    if (clean.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final next = List<String>.from(_history)..remove(clean)..insert(0, clean);
      if (next.length > 10) next.removeLast();
      await prefs.setStringList('mobile_search_history', next);
      if (mounted) setState(() => _history = next);
    }
    setState(() => _submittedQuery = clean);
    await _runSearch(page: 1, append: false);
  }

  Future<void> _removeHistory(String item) async {
    final prefs = await SharedPreferences.getInstance();
    final next = List<String>.from(_history)..remove(item);
    await prefs.setStringList('mobile_search_history', next);
    if (mounted) setState(() => _history = next);
  }

  void _resetFilters() {
    setState(() {
      _mediaType = 'all';
      _genre = '';
      _year = null;
      _minRating = null;
    });
    _runSearch(page: 1, append: false);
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
                    setState(() => _mediaType = v);
                    _runSearch(page: 1, append: false);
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
                    setState(() => _genre = v);
                    _runSearch(page: 1, append: false);
                  },
                ),
                const SizedBox(height: 12),
                StyledDropdownField<int?>(
                  label: 'Year / Decade',
                  value: _year,
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Any Year')),
                    DropdownMenuItem(value: 2020, child: Text('2020s')),
                    DropdownMenuItem(value: 2010, child: Text('2010s')),
                    DropdownMenuItem(value: 2000, child: Text('2000s')),
                    DropdownMenuItem(value: 1990, child: Text('1990s')),
                    DropdownMenuItem(value: 1980, child: Text('Classic (<1990)')),
                  ],
                  onChanged: (v) {
                    setSheetState(() {});
                    setState(() => _year = v);
                    _runSearch(page: 1, append: false);
                  },
                ),
                const SizedBox(height: 12),
                StyledDropdownField<double?>(
                  label: 'Minimum Rating',
                  value: _minRating,
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Any Rating')),
                    DropdownMenuItem(value: 6.0, child: Text('6.0+')),
                    DropdownMenuItem(value: 7.0, child: Text('7.0+')),
                    DropdownMenuItem(value: 8.0, child: Text('8.0+')),
                  ],
                  onChanged: (v) {
                    setSheetState(() {});
                    setState(() => _minRating = v);
                    _runSearch(page: 1, append: false);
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
    final hPad = isTablet ? 24.0 : 14.0;

    return Scaffold(
      backgroundColor: MobileTheme.background,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isTablet)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Search & Curated Lists',
                            style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                          ),
                          _modeToggle(compact: true),
                        ],
                      )
                    else ...[
                      const Text(
                        'Search & Curated Lists',
                        style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      _modeToggle(compact: false),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: TextField(
                              controller: _searchController,
                              textInputAction: TextInputAction.search,
                              onSubmitted: _submitQuery,
                              style: const TextStyle(color: Colors.white, fontSize: 14),
                              decoration: InputDecoration(
                                hintText: _isTitlesMode ? 'Search movies, TV shows, anime…' : 'Search curated Trakt lists…',
                                hintStyle: const TextStyle(color: MobileTheme.textMuted, fontSize: 13.5),
                                prefixIcon: const Icon(Icons.search_rounded, color: MobileTheme.textMuted, size: 20),
                                filled: true,
                                fillColor: MobileTheme.surface,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: MobileTheme.borderStrong),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: MobileTheme.accent),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (!isTablet && _isTitlesMode) ...[
                          const SizedBox(width: 8),
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              InkWell(
                                onTap: _openFilterSheet,
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: _activeFilterCount > 0
                                        ? MobileTheme.accent.withValues(alpha: 0.15)
                                        : MobileTheme.surface,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _activeFilterCount > 0 ? MobileTheme.accent : MobileTheme.borderStrong,
                                    ),
                                  ),
                                  child: const Icon(Icons.tune_rounded, color: MobileTheme.textBody, size: 19),
                                ),
                              ),
                              if (_activeFilterCount > 0)
                                Positioned(
                                  top: -4,
                                  right: -4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: const BoxDecoration(color: MobileTheme.accent, shape: BoxShape.circle),
                                    child: Text(
                                      '$_activeFilterCount',
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 46,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: MobileTheme.accent,
                              padding: EdgeInsets.symmetric(horizontal: isTablet ? 20 : 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: () => _submitQuery(_searchController.text),
                            child: isTablet
                                ? const Text('Search', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white))
                                : const Icon(Icons.search_rounded, color: Colors.white, size: 20),
                          ),
                        ),
                      ],
                    ),
                    if (_history.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _history.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final q = _history[i];
                            return Container(
                              padding: const EdgeInsets.only(left: 12, right: 4),
                              decoration: BoxDecoration(
                                color: MobileTheme.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: MobileTheme.borderSubtle),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      _searchController.text = q;
                                      _submitQuery(q);
                                    },
                                    child: Text(q, style: const TextStyle(color: MobileTheme.textBody, fontSize: 12)),
                                  ),
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    icon: const Icon(Icons.close_rounded, size: 14, color: MobileTheme.textMuted),
                                    onPressed: () => _removeHistory(q),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    if (isTablet && _isTitlesMode) ...[
                      const SizedBox(height: 12),
                      Wrap(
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
                              if (v == null) return;
                              setState(() => _mediaType = v);
                              _runSearch(page: 1, append: false);
                            },
                          ),
                          _inlineSelect<String>(
                            value: _genre,
                            items: [
                              const DropdownMenuItem(value: '', child: Text('All Genres')),
                              ..._genres.map((g) => DropdownMenuItem(value: g.slug, child: Text(g.name))),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() => _genre = v);
                              _runSearch(page: 1, append: false);
                            },
                          ),
                          _inlineSelect<int?>(
                            value: _year,
                            items: const [
                              DropdownMenuItem(value: null, child: Text('Any Year')),
                              DropdownMenuItem(value: 2020, child: Text('2020s')),
                              DropdownMenuItem(value: 2010, child: Text('2010s')),
                              DropdownMenuItem(value: 2000, child: Text('2000s')),
                              DropdownMenuItem(value: 1990, child: Text('1990s')),
                              DropdownMenuItem(value: 1980, child: Text('Classic (<1990)')),
                            ],
                            onChanged: (v) {
                              setState(() => _year = v);
                              _runSearch(page: 1, append: false);
                            },
                          ),
                          _inlineSelect<double?>(
                            value: _minRating,
                            items: const [
                              DropdownMenuItem(value: null, child: Text('Any Rating')),
                              DropdownMenuItem(value: 6.0, child: Text('6.0+')),
                              DropdownMenuItem(value: 7.0, child: Text('7.0+')),
                              DropdownMenuItem(value: 8.0, child: Text('8.0+')),
                            ],
                            onChanged: (v) {
                              setState(() => _minRating = v);
                              _runSearch(page: 1, append: false);
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: MobileTheme.textBody)),
                  ),
                ),
              )
            else if (_isLoading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(color: MobileTheme.accent)),
              )
            else if (_isTitlesMode)
              _movies.isEmpty
                  ? const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text('No titles found. Try adjusting filters.', style: TextStyle(color: MobileTheme.textSecondary)),
                      ),
                    )
                  : SliverMovieGrid(movies: _movies, padding: EdgeInsets.symmetric(horizontal: hPad))
            else
              _lists.isEmpty
                  ? const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text('No curated lists matched.', style: TextStyle(color: MobileTheme.textSecondary)),
                      ),
                    )
                  : SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      sliver: SliverLayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.crossAxisExtent >= 900 ? 3 : (constraints.crossAxisExtent >= 560 ? 2 : 1);
                          if (cols == 1) {
                            return SliverList.separated(
                              itemCount: _lists.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (_, i) => _listCard(_lists[i]),
                            );
                          }
                          return SliverGrid(
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              mainAxisExtent: 120,
                              crossAxisSpacing: 14,
                              mainAxisSpacing: 14,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (_, i) => _listCard(_lists[i]),
                              childCount: _lists.length,
                            ),
                          );
                        },
                      ),
                    ),
            if (_isLoadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent),
                    ),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }

  Widget _modeToggle({required bool compact}) {
    Widget seg(String label, bool titles) {
      final active = _isTitlesMode == titles;
      return InkWell(
        onTap: () {
          if (_isTitlesMode == titles) return;
          setState(() => _isTitlesMode = titles);
          _runSearch(page: 1, append: false);
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? MobileTheme.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : MobileTheme.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: MobileTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MobileTheme.borderSubtle),
      ),
      child: compact
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [seg('Movies & Shows', true), const SizedBox(width: 4), seg('Curated Lists', false)],
            )
          : Row(
              children: [
                Expanded(child: seg('Movies & Shows', true)),
                const SizedBox(width: 4),
                Expanded(child: seg('Curated Lists', false)),
              ],
            ),
    );
  }

  Widget _listCard(TraktList list) {
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ListMoviesScreen(list: list)),
        );
      },
      borderRadius: BorderRadius.circular(12),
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
            Row(
              children: [
                const Icon(Icons.video_collection_outlined, color: MobileTheme.accent, size: 17),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    list.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.star_rounded, color: MobileTheme.accent, size: 13),
                const SizedBox(width: 3),
                Text('${list.likes}', style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11.5)),
              ],
            ),
            if (list.description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                list.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 12),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              '${list.itemCount} titles${list.userName.isNotEmpty ? ' · by ${list.userName}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: MobileTheme.textMuted, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}
