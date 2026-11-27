import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_core/shared_core.dart';
import 'theme.dart';
import 'screens/home_screen.dart';
import 'screens/search_screen.dart';
import 'screens/library_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/details_screen.dart';
import 'screens/actor_screen.dart';
import 'screens/player_screen.dart';
import 'screens/lane_grid_screen.dart';

class _MobileHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => host.contains('tmdb.org');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _MobileHttpOverrides();
  MediaKit.ensureInitialized();
  await StorageService.instance.ensureCompletedLoaded();
  final savedUrl = await StorageService.instance.getApiBaseUrl();
  if (savedUrl != null && savedUrl.isNotEmpty) {
    ApiClient.instance = ApiClient(baseUrl: savedUrl);
  }
  runApp(const EzMVMobileApp());
}

class EzMVMobileApp extends StatelessWidget {
  const EzMVMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EzMV',
      theme: MobileTheme.darkTheme,
      debugShowCheckedModeBanner: false,
      home: const MobileRootScreen(),
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/details':
            final args = settings.arguments;
            if (args is MovieSummary) {
              return MaterialPageRoute(
                builder: (_) => DetailsScreen(movie: args),
              );
            } else if (args is Map<String, dynamic>) {
              return MaterialPageRoute(
                builder: (_) => DetailsScreen(
                  imdbId: args['imdbId'] as String? ?? '',
                  mediaType: args['mediaType'] as String? ?? 'movie',
                  tmdbId: args['tmdbId'] as int?,
                  movie: args['movie'] as MovieSummary?,
                ),
              );
            }
            break;
          case '/actor':
            final args = settings.arguments;
            if (args is ActorSummary) {
              return MaterialPageRoute(
                builder: (_) => ActorScreen(
                  tmdbId: args.tmdbId,
                  actorName: args.name,
                  profilePath: args.profilePath,
                ),
              );
            } else if (args is Map<String, dynamic>) {
              return MaterialPageRoute(
                builder: (_) => ActorScreen(
                  tmdbId: (args['tmdbId'] as num?)?.toInt() ?? 0,
                  actorName: args['actorName'] as String? ?? 'Actor',
                  profilePath: args['profilePath'] as String?,
                ),
              );
            }
            break;
          case '/player':
            final args = settings.arguments;
            if (args is Map<String, dynamic>) {
              return MaterialPageRoute(
                builder: (_) => PlayerScreen.fromMap(args),
              );
            }
            break;
          case '/lane_grid':
            final args = settings.arguments;
            if (args is Map<String, dynamic>) {
              return MaterialPageRoute(
                builder: (_) => LaneGridScreen(
                  dashboardId: args['dashboardId'] as String? ?? 'tamil',
                  laneId: args['laneId'] as String? ?? '',
                  laneTitle: args['laneTitle'] as String? ?? '',
                  initialMovies: (args['initialMovies'] as List?)?.cast<MovieSummary>() ?? const [],
                ),
              );
            }
            break;
        }
        return null;
      },
    );
  }
}

class MobileRootScreen extends StatefulWidget {
  const MobileRootScreen({super.key});

  @override
  State<MobileRootScreen> createState() => _MobileRootScreenState();
}

class _MobileRootScreenState extends State<MobileRootScreen> {
  int _currentIndex = 0;
  final GlobalKey<SettingsScreenState> _settingsKey = GlobalKey<SettingsScreenState>();

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = [
      const HomeScreen(),
      const SearchScreen(),
      const LibraryScreen(),
      SettingsScreen(key: _settingsKey),
    ];
  }

  void _onTabSelected(int index) {
    if (index == 3) {
      _settingsKey.currentState?.loadCacheInfo();
    }
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: MobileTheme.surface,
          border: Border(
            top: BorderSide(color: Colors.white10, width: 0.8),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                _buildNavItem(0, Icons.home_outlined, Icons.home_filled, 'Home'),
                _buildNavItem(1, Icons.search_outlined, Icons.search, 'Search'),
                _buildNavItem(2, Icons.video_library_outlined, Icons.video_library_rounded, 'Library'),
                _buildNavItem(3, Icons.settings_outlined, Icons.settings, 'Settings'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, IconData activeIcon, String label) {
    final isSelected = _currentIndex == index;
    return Expanded(
      child: Center(
        child: InkResponse(
          onTap: () => _onTabSelected(index),
          radius: 26,
          containedInkWell: false,
          highlightShape: BoxShape.circle,
          splashFactory: InkRipple.splashFactory,
          splashColor: MobileTheme.accent.withValues(alpha: 0.3),
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSelected ? activeIcon : icon,
                  size: 22,
                  color: isSelected ? MobileTheme.accent : MobileTheme.textMuted,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    color: isSelected ? MobileTheme.accent : MobileTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
