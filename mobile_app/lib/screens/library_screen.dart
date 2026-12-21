import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/movie_card.dart';
import 'details_screen.dart';
import 'list_movies_screen.dart';
import 'player_screen.dart';

enum _LibraryTab { continueWatching, watchlist, history, lists }

class LibraryScreen extends StatefulWidget {
  final VoidCallback? onOpenSettings;
  final VoidCallback? onBrowseHome;
  final VoidCallback? onLibraryChanged;

  const LibraryScreen({
    super.key,
    this.onOpenSettings,
    this.onBrowseHome,
    this.onLibraryChanged,
  });

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryTab _tab = _LibraryTab.continueWatching;
  List<ContinueWatchingEntry> _continueItems = [];
  List<MovieSummary> _watchlist = [];
  List<LibraryHistoryItem> _historyItems = [];
  List<TraktList> _starredLists = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final results = await Future.wait([
      StorageService.instance.getContinueWatching(),
      StorageService.instance.getWatchlist(),
      StorageService.instance.getLibraryHistory(),
      StorageService.instance.getStarredLists(),
    ]);

    if (mounted) {
      setState(() {
        _continueItems = results[0] as List<ContinueWatchingEntry>;
        _watchlist = results[1] as List<MovieSummary>;
        _historyItems = results[2] as List<LibraryHistoryItem>;
        _starredLists = results[3] as List<TraktList>;
        _isLoading = false;
      });
    }
    widget.onLibraryChanged?.call();
  }

  Future<void> _clearHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: MobileTheme.surfaceElevated,
        title: const Text('Clear Watch History?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'This will remove all continue watching and watch history from this device.',
          style: TextStyle(color: MobileTheme.textBody),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: MobileTheme.textSecondary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await StorageService.instance.clearAllHistory();
      await _loadData();
    }
  }

  Future<void> _resumeEntry(ContinueWatchingEntry entry, {bool fromStart = false}) async {
    final summary = entry.toMovieSummary();
    final epLabel = (entry.isTv && entry.season != null && entry.episode != null)
        ? ' S${entry.season}E${entry.episode}'
        : '';
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          movieTitle: '${summary.title}$epLabel',
          imdbId: summary.imdbId,
          tmdbId: summary.tmdbId,
          mediaType: summary.mediaType,
          season: entry.season,
          episode: entry.episode,
          initialPositionSeconds: fromStart ? 0 : entry.positionMs ~/ 1000,
          posterPath: summary.posterPath,
          backdropPath: summary.backdropPath,
          overview: summary.overview,
          releaseDate: summary.releaseDate,
          ratingScore: summary.ratingScore,
          voteCount: summary.voteCount,
          genres: summary.genres.map((g) => g.name).toList(),
          originalLanguage: summary.originalLanguage,
          runtimeMinutes: summary.runtime,
        ),
      ),
    );
    _loadData();
  }

  String _formatRemaining(int posMs, int durMs) {
    if (durMs <= 0) return 'In progress';
    final leftMin = ((durMs - posMs) / 60000).round().clamp(1, 9999);
    return '${leftMin}m left';
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MobileBreakpoints.isTablet(context);
    final hPad = isTablet ? 24.0 : 14.0;

    return Scaffold(
      backgroundColor: MobileTheme.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: MobileTheme.accent,
          backgroundColor: MobileTheme.surfaceElevated,
          onRefresh: _loadData,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'My Library',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: isTablet ? 24 : 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (_historyItems.isNotEmpty)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: MobileTheme.textSecondary,
                            backgroundColor: MobileTheme.surface,
                            side: const BorderSide(color: MobileTheme.borderStrong),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: _clearHistory,
                          icon: const Icon(Icons.delete_outline_rounded, size: 16),
                          label: Text(
                            isTablet ? 'Clear Watch History' : 'Clear',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      if (!isTablet && widget.onOpenSettings != null) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: widget.onOpenSettings,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: MobileTheme.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: MobileTheme.borderStrong),
                            ),
                            child: const Icon(Icons.settings_outlined, color: MobileTheme.textBody, size: 18),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    children: [
                      _tabChip(
                        _LibraryTab.continueWatching,
                        isTablet
                            ? 'Continue Watching (${_continueItems.length})'
                            : 'Continue (${_continueItems.length})',
                      ),
                      const SizedBox(width: 8),
                      _tabChip(_LibraryTab.watchlist, 'Watchlist (${_watchlist.length})'),
                      const SizedBox(width: 8),
                      _tabChip(_LibraryTab.history, 'History (${_historyItems.length})'),
                      const SizedBox(width: 8),
                      _tabChip(
                        _LibraryTab.lists,
                        isTablet ? 'Starred Lists (${_starredLists.length})' : 'Lists (${_starredLists.length})',
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
              if (_isLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator(color: MobileTheme.accent)),
                )
              else
                ..._buildTabSlivers(isTablet, hPad),
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabChip(_LibraryTab tab, String label) {
    final active = _tab == tab;
    return InkWell(
      onTap: () => setState(() => _tab = tab),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? MobileTheme.accent : MobileTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? MobileTheme.accent : MobileTheme.borderSubtle),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : MobileTheme.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTabSlivers(bool isTablet, double hPad) {
    switch (_tab) {
      case _LibraryTab.continueWatching:
        if (_continueItems.isEmpty) {
          return [
            _emptySliver(
              hPad,
              'Nothing in progress yet. Start playing any movie or episode from Home.',
              actionLabel: widget.onBrowseHome != null ? 'Browse Home' : null,
              onAction: widget.onBrowseHome,
            ),
          ];
        }
        if (!isTablet) {
          return [
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              sliver: SliverList.separated(
                itemCount: _continueItems.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _mobileResumeRow(_continueItems[index]),
              ),
            ),
          ];
        }
        return [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final cols = MobileBreakpoints.gridColumns(constraints.crossAxisExtent);
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    childAspectRatio: 0.52,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final entry = _continueItems[index];
                      final epTag = (entry.isTv && entry.season != null && entry.episode != null)
                          ? 'S${entry.season} E${entry.episode}'
                          : null;
                      return MovieCard(
                        movie: entry.toMovieSummary(),
                        width: double.infinity,
                        progress: entry.progress,
                        subtitle: epTag,
                        onTap: () => _resumeEntry(entry),
                        onLongPress: () => _showContinueActions(entry),
                      );
                    },
                    childCount: _continueItems.length,
                  ),
                );
              },
            ),
          ),
        ];

      case _LibraryTab.watchlist:
        if (_watchlist.isEmpty) {
          return [_emptySliver(hPad, 'Your watchlist is empty. Tap + Watchlist on any title to save it here.')];
        }
        return [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            sliver: _adaptiveMovieGrid(
              items: _watchlist,
              isWatchedFn: (_) => false,
              onLongPressFn: (idx) => _showWatchlistActions(_watchlist[idx]),
            ),
          ),
        ];

      case _LibraryTab.history:
        if (_historyItems.isEmpty) {
          return [_emptySliver(hPad, 'No watch history recorded on this device yet.')];
        }
        return [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            sliver: _adaptiveMovieGrid(
              items: _historyItems.map((e) => e.toMovieSummary()).toList(),
              isWatchedFn: (idx) =>
                  _historyItems[idx].state == LibraryMediaState.completed ||
                  _historyItems[idx].state == LibraryMediaState.caughtUp,
              onLongPressFn: (idx) => _showHistoryActions(_historyItems[idx]),
            ),
          ),
        ];

      case _LibraryTab.lists:
        if (_starredLists.isEmpty) {
          return [_emptySliver(hPad, 'No starred lists yet. Browse Curated Lists under Search to save lists.')];
        }
        return [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.crossAxisExtent >= 900 ? 3 : (constraints.crossAxisExtent >= 560 ? 2 : 1);
                if (cols == 1) {
                  return SliverList.separated(
                    itemCount: _starredLists.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _starredListCard(_starredLists[i]),
                  );
                }
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisExtent: 112,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => _starredListCard(_starredLists[i]),
                    childCount: _starredLists.length,
                  ),
                );
              },
            ),
          ),
        ];
    }
  }

  Widget _mobileResumeRow(ContinueWatchingEntry entry) {
    final movie = entry.toMovieSummary();
    final thumb = movie.backdropUrlSized('w300').isNotEmpty ? movie.backdropUrlSized('w300') : movie.posterUrl;
    final sub = (entry.isTv && entry.season != null && entry.episode != null)
        ? 'S${entry.season} E${entry.episode} · ${_formatRemaining(entry.positionMs, entry.durationMs)}'
        : _formatRemaining(entry.positionMs, entry.durationMs);

    return InkWell(
      onLongPress: () => _showContinueActions(entry),
      borderRadius: BorderRadius.circular(12),
      child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: MobileTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MobileTheme.borderSubtle),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _resumeEntry(entry),
            borderRadius: BorderRadius.circular(8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 104,
                height: 60,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    thumb.isNotEmpty
                        ? Image.network(
                            thumb,
                            fit: BoxFit.cover,
                            cacheWidth: (104 * MediaQuery.devicePixelRatioOf(context)).round().clamp(160, 300),
                            errorBuilder: (_, __, ___) => Container(color: MobileTheme.rail),
                          )
                        : Container(color: MobileTheme.rail),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        value: entry.progress.clamp(0.05, 1.0),
                        backgroundColor: MobileTheme.surfaceElevatedHover,
                        valueColor: const AlwaysStoppedAnimation<Color>(MobileTheme.accent),
                        minHeight: 3.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DetailsScreen(movie: movie)),
                ).then((_) => _loadData());
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    movie.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: () => _resumeEntry(entry),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: MobileTheme.accent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.more_vert_rounded, color: MobileTheme.textSecondary, size: 20),
            onPressed: () => _showContinueActions(entry),
          ),
        ],
      ),
    ),
    );
  }

  Widget _adaptiveMovieGrid({
    required List<MovieSummary> items,
    required bool Function(int index) isWatchedFn,
    void Function(int index)? onLongPressFn,
  }) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final cols = MobileBreakpoints.gridColumns(constraints.crossAxisExtent);
        return SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            childAspectRatio: 0.52,
            crossAxisSpacing: cols <= 2 ? 12 : 16,
            mainAxisSpacing: 16,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) => MovieCard(
              movie: items[index],
              width: double.infinity,
              isWatched: isWatchedFn(index),
              onLongPress: onLongPressFn != null ? () => onLongPressFn(index) : null,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DetailsScreen(movie: items[index])),
                ).then((_) => _loadData());
              },
            ),
            childCount: items.length,
          ),
        );
      },
    );
  }

  Future<void> _showContinueActions(ContinueWatchingEntry entry) async {
    final movie = entry.toMovieSummary();
    await _showActionSheet(
      title: entry.title,
      actions: [
        _SheetAction(Icons.play_arrow_rounded, 'Resume', () => _resumeEntry(entry)),
        _SheetAction(Icons.replay_rounded, 'Start Over', () => _resumeEntry(entry, fromStart: true)),
        _SheetAction(Icons.visibility_off_outlined, 'Remove from Continue Watching', () async {
          await StorageService.instance.removeContinueWatching(movie.imdbId, tmdbId: movie.tmdbId, mediaType: movie.mediaType);
          await _loadData();
        }),
        _SheetAction(Icons.delete_outline_rounded, 'Remove from History', () async {
          await StorageService.instance.removeCompletedByIds(movie.imdbId, tmdbId: movie.tmdbId, mediaType: movie.mediaType);
          await _loadData();
        }, isDestructive: true),
      ],
    );
  }

  Future<void> _showHistoryActions(LibraryHistoryItem item) async {
    final movie = item.toMovieSummary();
    await _showActionSheet(
      title: item.title,
      actions: [
        _SheetAction(Icons.info_outline_rounded, 'Open Details', () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => DetailsScreen(movie: movie))).then((_) => _loadData());
        }),
        _SheetAction(Icons.delete_outline_rounded, 'Remove from History', () async {
          await StorageService.instance.removeHistoryItem(item.mediaKey);
          await _loadData();
        }, isDestructive: true),
      ],
    );
  }

  Future<void> _showWatchlistActions(MovieSummary movie) async {
    await _showActionSheet(
      title: movie.title,
      actions: [
        _SheetAction(Icons.info_outline_rounded, 'Open Details', () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => DetailsScreen(movie: movie))).then((_) => _loadData());
        }),
        _SheetAction(Icons.bookmark_remove_outlined, 'Remove from Watchlist', () async {
          await StorageService.instance.removeFromWatchlist(movie.imdbId, tmdbId: movie.tmdbId);
          await _loadData();
        }, isDestructive: true),
      ],
    );
  }

  Future<void> _showActionSheet({required String title, required List<_SheetAction> actions}) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: MobileTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
                child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
              ),
              for (final a in actions)
                ListTile(
                  leading: Icon(a.icon, color: a.isDestructive ? Colors.redAccent : Colors.white70, size: 21),
                  title: Text(a.label, style: TextStyle(color: a.isDestructive ? Colors.redAccent : Colors.white, fontSize: 14)),
                  onTap: () {
                    Navigator.pop(ctx);
                    a.onTap();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _starredListCard(TraktList list) {
    return InkWell(
      onLongPress: () => _showActionSheet(
        title: list.name,
        actions: [
          _SheetAction(Icons.delete_outline_rounded, 'Remove Starred List', () async {
            await StorageService.instance.removeStarredList(list.id);
            await _loadData();
          }, isDestructive: true),
        ],
      ),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ListMoviesScreen(list: list)),
        ).then((_) => _loadData());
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
                const Icon(Icons.star_rounded, color: MobileTheme.accent, size: 15),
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
              '${list.itemCount} titles',
              style: const TextStyle(color: MobileTheme.textMuted, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptySliver(double hPad, String msg, {String? actionLabel, VoidCallback? onAction}) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 44),
          decoration: BoxDecoration(
            color: MobileTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: MobileTheme.borderSubtle),
          ),
          child: Column(
            children: [
              Text(
                msg,
                textAlign: TextAlign.center,
                style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 13.5),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MobileTheme.accent,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onAction,
                  child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;
  const _SheetAction(this.icon, this.label, this.onTap, {this.isDestructive = false});
}
