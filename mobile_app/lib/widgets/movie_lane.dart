import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../screens/lane_grid_screen.dart';
import '../theme.dart';
import 'movie_card.dart';

class MovieLane extends StatefulWidget {
  final String title;
  final List<MovieSummary> movies;
  final String? laneId;
  final String? dashboardId;
  final String? subtitle;
  final VoidCallback? onSeeAll;
  final VoidCallback? onLoadMore;
  final bool hasMore;
  final bool isLoadingMore;
  final Set<String> watchedKeys;

  const MovieLane({
    super.key,
    required this.title,
    required this.movies,
    this.laneId,
    this.dashboardId,
    this.subtitle,
    this.onSeeAll,
    this.onLoadMore,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.watchedKeys = const {},
  });

  @override
  State<MovieLane> createState() => _MovieLaneState();
}

class _MovieLaneState extends State<MovieLane> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _navigateToGrid(BuildContext context) {
    if (widget.onSeeAll != null) {
      widget.onSeeAll!();
    } else if (widget.laneId != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LaneGridScreen(
            dashboardId: widget.dashboardId ?? 'tamil',
            laneId: widget.laneId!,
            laneTitle: widget.title,
            initialMovies: widget.movies,
          ),
        ),
      );
    }
  }

  void _scrollBy(int dir) {
    if (!_scrollController.hasClients) return;
    final offset = (_scrollController.offset + dir * 480).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      offset,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.movies.isEmpty) return const SizedBox.shrink();

    final isTablet = MobileBreakpoints.isTablet(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final cardWidth = isTablet ? 182.0 : ((screenW - 28 - 24) / 2.35).clamp(132.0, 172.0);
    final cardHeight = cardWidth * 1.5;
    final gap = isTablet ? 18.0 : 12.0;
    final hPad = isTablet ? 24.0 : 14.0;
    final canOpenGrid = widget.onSeeAll != null || widget.laneId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: isTablet ? 18 : 16,
                        fontWeight: FontWeight.bold,
                        color: MobileTheme.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                      Text(
                        widget.subtitle!,
                        style: const TextStyle(fontSize: 12, color: MobileTheme.textSecondary),
                      ),
                  ],
                ),
              ),
              if (isTablet) ...[
                _laneArrowBtn(Icons.chevron_left_rounded, () => _scrollBy(-1)),
                const SizedBox(width: 6),
                _laneArrowBtn(Icons.chevron_right_rounded, () => _scrollBy(1)),
                const SizedBox(width: 8),
              ],
              if (canOpenGrid)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _navigateToGrid(context),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Text(
                      'See All',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: MobileTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: cardHeight + 62,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.pixels >= notification.metrics.maxScrollExtent - 180) {
                if (widget.hasMore && !widget.isLoadingMore && widget.onLoadMore != null) {
                  widget.onLoadMore!();
                }
              }
              return false;
            },
            child: ListView.builder(
              controller: _scrollController,
              padding: EdgeInsets.only(left: hPad, right: (hPad - gap).clamp(0.0, hPad)),
              scrollDirection: Axis.horizontal,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              itemExtent: cardWidth + gap,
              itemCount: widget.movies.length + (widget.hasMore || widget.isLoadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= widget.movies.length) {
                  return Padding(
                    padding: EdgeInsets.only(right: gap),
                    child: const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: MobileTheme.accent),
                      ),
                    ),
                  );
                }
                final movie = widget.movies[index];
                final key = '${movie.mediaType}:${movie.tmdbId ?? movie.imdbId}';
                return Padding(
                  padding: EdgeInsets.only(right: gap),
                  child: MovieCard(
                    movie: movie,
                    width: cardWidth,
                    height: cardHeight,
                    isWatched: widget.watchedKeys.contains(key),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _laneArrowBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: MobileTheme.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: MobileTheme.borderSubtle),
        ),
        child: Icon(icon, size: 18, color: MobileTheme.textSecondary),
      ),
    );
  }
}
