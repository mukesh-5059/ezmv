import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/movie_grid.dart';

class LaneGridScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MobileTheme.background,
      appBar: AppBar(
        title: Text(laneTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: MovieGrid(
        initialMovies: initialMovies,
        onFetchPage: (page, {genreId, year}) async {
          final lane = await ApiClient.instance.getLane(
            dashboardId,
            laneId,
            page: page,
            genre: genreId?.toString(),
            year: year,
          );
          return lane.items;
        },
      ),
    );
  }
}
