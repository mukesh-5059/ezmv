import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/actor_lane.dart';
import '../widgets/movie_card.dart';
import '../widgets/movie_lane.dart';
import 'details_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isLoading = true;
  String? _errorMessage;

  List<DashboardMeta> _dashboards = const [
    DashboardMeta(id: 'tamil', title: 'Tamil'),
    DashboardMeta(id: 'english', title: 'English'),
    DashboardMeta(id: 'anime', title: 'Anime'),
  ];
  String _selectedDashboardId = 'tamil';

  Dashboard? _dashboard;
  List<ContinueWatchingEntry> _continueWatching = [];
  List<ActorSummary> _actors = [];
  final Set<String> _loadingLaneIds = {};
  int _activeBillboardIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadDashboardsMeta();
    _loadDashboardData();
  }

  Future<void> _loadDashboardsMeta() async {
    try {
      final metas = await ApiClient.instance.getDashboards();
      if (metas.isNotEmpty && mounted) {
        setState(() => _dashboards = metas);
      }
    } catch (_) {}
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final dashboard = await ApiClient.instance.getDashboard(_selectedDashboardId);
      final cw = await StorageService.instance.getContinueWatching();
      final actors = _selectedDashboardId == 'tamil'
          ? await ApiClient.instance.getActors()
          : <ActorSummary>[];

      if (mounted) {
        setState(() {
          _dashboard = dashboard;
          _continueWatching = cw;
          _actors = actors;
          _isLoading = false;
          _activeBillboardIndex = 0;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load dashboard: $e';
        });
      }
    }
  }

  Future<void> _loadMoreLane(DashboardLane lane) async {
    if (_loadingLaneIds.contains(lane.id) || !lane.hasMore || lane.nextPage == null) return;
    setState(() => _loadingLaneIds.add(lane.id));

    try {
      final updatedLane = await ApiClient.instance.getLane(
        _selectedDashboardId,
        lane.id,
        page: lane.nextPage!,
      );

      if (mounted) {
        setState(() {
          _loadingLaneIds.remove(lane.id);
          if (updatedLane.items.isNotEmpty) {
            lane.items.addAll(updatedLane.items);
            final idx = _dashboard?.lanes.indexWhere((l) => l.id == lane.id) ?? -1;
            if (idx != -1 && _dashboard != null) {
              _dashboard!.lanes[idx] = DashboardLane(
                id: lane.id,
                title: lane.title,
                items: lane.items,
                page: updatedLane.page,
                totalPages: updatedLane.totalPages,
                totalItems: updatedLane.totalItems,
                hasMore: updatedLane.hasMore,
                nextPage: updatedLane.nextPage,
              );
            }
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingLaneIds.remove(lane.id));
      }
    }
  }

  void _onDashboardSelected(String id) {
    if (_selectedDashboardId == id) return;
    setState(() => _selectedDashboardId = id);
    _loadDashboardData();
  }

  Widget _buildDashboardTabs() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: MobileTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white12, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: _dashboards.map((meta) {
          final isSelected = _selectedDashboardId == meta.id;
          return GestureDetector(
            onTap: () => _onDashboardSelected(meta.id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: isSelected ? MobileTheme.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                meta.title,
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white60,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBillboard(List<MovieSummary> billboard) {
    if (billboard.isEmpty) return const SizedBox.shrink();
    final movie = billboard[_activeBillboardIndex % billboard.length];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DetailsScreen(movie: movie),
            ),
          );
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                movie.backdropUrl.isNotEmpty
                    ? Image.network(
                        movie.backdropUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(color: MobileTheme.surfaceElevated),
                      )
                    : Container(color: MobileTheme.surfaceElevated),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.35),
                        Colors.black.withValues(alpha: 0.95),
                      ],
                      stops: const [0.3, 0.6, 1.0],
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  left: 14,
                  right: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        movie.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (movie.ratingScore > 0) ...[
                            const Icon(Icons.star_rounded, color: Colors.amber, size: 14),
                            const SizedBox(width: 3),
                            Text(
                              movie.formattedRating,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (movie.year.isNotEmpty) ...[
                            Text(
                              movie.year,
                              style: const TextStyle(color: Colors.white70, fontSize: 11),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: MobileTheme.accent,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              movie.isTv ? 'TV' : 'MOVIE',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (movie.overview.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          movie.overview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContinueWatching() {
    if (_continueWatching.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            'Continue Watching',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: MobileTheme.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
        ),
        SizedBox(
          height: 180 + 42,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: _continueWatching.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final entry = _continueWatching[index];
              final movie = entry.toMovieSummary();
              final epTag = (entry.isTv && entry.season != null && entry.episode != null)
                  ? 'S${entry.season}E${entry.episode}'
                  : null;

              return MovieCard(
                movie: movie,
                progress: entry.progress,
                episodeTag: epTag,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DetailsScreen(movie: movie),
                    ),
                  ).then((_) => _loadDashboardData());
                },
              );
            },
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: MobileTheme.accent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'EZMV',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'Movies & Series',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          _buildDashboardTabs(),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: MobileTheme.accent));
    }
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, color: Colors.white38, size: 48),
            const SizedBox(height: 12),
            Text(_errorMessage!, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
              onPressed: _loadDashboardData,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final lanes = _dashboard?.lanes ?? [];
    final billboard = _dashboard?.billboard ?? [];

    return RefreshIndicator(
      color: MobileTheme.accent,
      backgroundColor: MobileTheme.surfaceElevated,
      onRefresh: _loadDashboardData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          _buildBillboard(billboard),
          _buildContinueWatching(),
          if (_actors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActorLane(
                title: 'Featured Cast & Creators',
                actors: _actors,
              ),
            ),
          ...lanes.map((lane) {
            return Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: MovieLane(
                title: lane.title,
                laneId: lane.id,
                dashboardId: _selectedDashboardId,
                movies: lane.items,
                hasMore: lane.hasMore,
                isLoadingMore: _loadingLaneIds.contains(lane.id),
                onLoadMore: () => _loadMoreLane(lane),
              ),
            );
          }),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
