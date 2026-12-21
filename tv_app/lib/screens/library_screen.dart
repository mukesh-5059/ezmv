import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/tv_focus_button.dart';
import '../widgets/tv_focus_card.dart';
import 'details_screen.dart';

enum _LibraryTab { watchlist, history }

enum _HistoryFilter { all, watching, caughtUp, completed, movies, series }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryTab _activeTab = _LibraryTab.watchlist;
  _HistoryFilter _historyFilter = _HistoryFilter.all;
  bool _isLoading = true;

  List<MovieSummary> _watchlist = [];
  List<LibraryHistoryItem> _history = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final watchlist = await StorageService.instance.getWatchlist();
    final history = await StorageService.instance.getLibraryHistory();
    if (!mounted) return;
    setState(() {
      _watchlist = watchlist;
      _history = history;
      _isLoading = false;
    });
  }

  List<LibraryHistoryItem> get _filteredHistory {
    switch (_historyFilter) {
      case _HistoryFilter.all:
        return _history;
      case _HistoryFilter.watching:
        return _history.where((e) => e.state == LibraryMediaState.watching).toList();
      case _HistoryFilter.caughtUp:
        return _history.where((e) => e.state == LibraryMediaState.caughtUp).toList();
      case _HistoryFilter.completed:
        return _history.where((e) => e.state == LibraryMediaState.completed).toList();
      case _HistoryFilter.movies:
        return _history.where((e) => e.isMovie).toList();
      case _HistoryFilter.series:
        return _history.where((e) => e.isTv).toList();
    }
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVTheme.surfaceElevated,
        title: const Text('Clear Watch History', style: TextStyle(color: Colors.white)),
        content: const Text(
          'This removes all watch progress, episode history, and completed items. Watchlist items are kept.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TvFocusButton(
            label: 'Cancel',
            isPrimary: false,
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          TvFocusButton(
            label: 'Clear',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await StorageService.instance.clearAllHistory();
      await _loadData();
    }
  }

  Future<void> _openDetails(MovieSummary movie) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DetailsScreen(
          imdbId: movie.imdbId,
          mediaType: movie.mediaType,
          tmdbId: movie.tmdbId,
          initialMovie: movie,
        ),
      ),
    );
    if (mounted) {
      _loadData();
    }
  }

  String _historyBadge(LibraryHistoryItem item) {
    if (item.state == LibraryMediaState.caughtUp) return 'CAUGHT UP';
    if (item.state == LibraryMediaState.completed) return 'COMPLETED';
    if (item.isTv && item.activeSeason != null) {
      return item.isUpNext
          ? 'NEXT S${item.activeSeason}E${item.activeEpisode ?? 1}'
          : 'S${item.activeSeason} E${item.activeEpisode ?? 1}';
    }
    return '';
  }

  String _historySubtitle(LibraryHistoryItem item) {
    if (item.isTv) {
      final epCount = item.completedEpisodesCount;
      final statusTag = item.isOngoing ? 'Ongoing' : 'Ended';
      return epCount > 0 ? '$epCount eps • $statusTag' : statusTag;
    }
    if (item.releaseDate != null && item.releaseDate!.length >= 4) {
      return item.releaseDate!.substring(0, 4);
    }
    return 'Movie';
  }

  @override
  Widget build(BuildContext context) {
    final filteredHistory = _filteredHistory;

    return Scaffold(
      backgroundColor: TVTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TVTheme.overscanMargin,
            vertical: 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TvFocusButton(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    isPrimary: false,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 20),
                  const Text(
                    'Library',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 28),
                  TvFocusButton(
                    label: 'Watchlist (${_watchlist.length})',
                    icon: Icons.bookmark_rounded,
                    isPrimary: _activeTab == _LibraryTab.watchlist,
                    autofocus: _activeTab == _LibraryTab.watchlist,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    onPressed: () => setState(() => _activeTab = _LibraryTab.watchlist),
                  ),
                  const SizedBox(width: 12),
                  TvFocusButton(
                    label: 'History (${_history.length})',
                    icon: Icons.history_rounded,
                    isPrimary: _activeTab == _LibraryTab.history,
                    autofocus: _activeTab == _LibraryTab.history,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    onPressed: () => setState(() => _activeTab = _LibraryTab.history),
                  ),
                  const Spacer(),
                  if (_activeTab == _LibraryTab.history && _history.isNotEmpty)
                    TvFocusButton(
                      label: 'Clear History',
                      icon: Icons.delete_outline_rounded,
                      isPrimary: false,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      onPressed: _confirmClearHistory,
                    ),
                ],
              ),
              if (_activeTab == _LibraryTab.history) ...[
                const SizedBox(height: 16),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterBtn('All', _HistoryFilter.all),
                      const SizedBox(width: 10),
                      _buildFilterBtn('Watching', _HistoryFilter.watching),
                      const SizedBox(width: 10),
                      _buildFilterBtn('Caught Up', _HistoryFilter.caughtUp),
                      const SizedBox(width: 10),
                      _buildFilterBtn('Completed', _HistoryFilter.completed),
                      const SizedBox(width: 10),
                      _buildFilterBtn('Movies', _HistoryFilter.movies),
                      const SizedBox(width: 10),
                      _buildFilterBtn('Series', _HistoryFilter.series),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: TVTheme.primary, strokeWidth: 3),
                      )
                    : _activeTab == _LibraryTab.watchlist
                        ? _buildWatchlistGrid()
                        : _buildHistoryGrid(filteredHistory),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterBtn(String label, _HistoryFilter filter) {
    final active = _historyFilter == filter;
    return TvFocusButton(
      label: label,
      isPrimary: active,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      fontSize: 13,
      onPressed: () => setState(() => _historyFilter = filter),
    );
  }

  Widget _buildWatchlistGrid() {
    if (_watchlist.isEmpty) {
      return const Center(
        child: Text(
          'Your Watchlist is empty. Add movies or series from their Details page.',
          style: TextStyle(color: TVTheme.textSecondary, fontSize: 16),
        ),
      );
    }

    return GridView.builder(
      clipBehavior: Clip.none,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 175,
        mainAxisSpacing: 18,
        crossAxisSpacing: 14,
        childAspectRatio: 0.56,
      ),
      itemCount: _watchlist.length,
      itemBuilder: (ctx, idx) {
        final movie = _watchlist[idx];
        return TvFocusCard(
          posterUrl: movie.posterUrl,
          title: movie.title,
          width: 150,
          height: 220,
          isTv: movie.isTv,
          isCompleted: !movie.isTv && StorageService.instance.isCompletedSync(movie.imdbId),
          rating: movie.ratingScore > 0 ? movie.ratingScore : null,
          year: movie.year.isNotEmpty ? movie.year : null,
          showTitleBelow: true,
          onTap: () => _openDetails(movie),
          onLongPress: () => _showCardActions(
            title: movie.title,
            movie: movie,
            removeLabel: 'Remove from Watchlist',
            onRemove: () async {
              await StorageService.instance.removeFromWatchlist(movie.imdbId, tmdbId: movie.tmdbId);
              await _loadData();
            },
          ),
        );
      },
    );
  }

  Widget _buildHistoryGrid(List<LibraryHistoryItem> items) {
    if (items.isEmpty) {
      return const Center(
        child: Text(
          'No items match this history filter.',
          style: TextStyle(color: TVTheme.textSecondary, fontSize: 16),
        ),
      );
    }

    return GridView.builder(
      clipBehavior: Clip.none,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 175,
        mainAxisSpacing: 18,
        crossAxisSpacing: 14,
        childAspectRatio: 0.56,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, idx) {
        final item = items[idx];
        final badge = _historyBadge(item);
        return TvFocusCard(
          posterUrl: item.posterUrl,
          title: item.title,
          width: 150,
          height: 220,
          isTv: item.isTv,
          isCompleted: item.state == LibraryMediaState.completed,
          progress: item.state == LibraryMediaState.watching ? item.activeProgress : 0.0,
          qualityBadge: badge.isNotEmpty ? badge : null,
          year: _historySubtitle(item),
          showTitleBelow: true,
          onTap: () => _openDetails(item.toMovieSummary()),
          onLongPress: () => _showCardActions(
            title: item.title,
            movie: item.toMovieSummary(),
            removeLabel: 'Remove from History',
            onRemove: () async {
              await StorageService.instance.removeHistoryItem(item.mediaKey);
              await _loadData();
            },
          ),
        );
      },
    );
  }

  Future<void> _showCardActions({
    required String title,
    required MovieSummary movie,
    required String removeLabel,
    required Future<void> Function() onRemove,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVTheme.surfaceElevated,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
        actions: [
          TvFocusButton(
            label: 'Open Details',
            isPrimary: false,
            autofocus: true,
            onPressed: () {
              Navigator.pop(ctx);
              _openDetails(movie);
            },
          ),
          TvFocusButton(
            label: removeLabel,
            isPrimary: false,
            icon: Icons.delete_outline_rounded,
            onPressed: () async {
              Navigator.pop(ctx);
              await onRemove();
            },
          ),
        ],
      ),
    );
  }
}
