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
      title: 'EzMv',
      theme: MobileTheme.darkTheme,
      debugShowCheckedModeBanner: false,
      home: const MobileRootScreen(),
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/details':
            final args = settings.arguments;
            if (args is MovieSummary) {
              return MaterialPageRoute(builder: (_) => DetailsScreen(movie: args));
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
              return MaterialPageRoute(builder: (_) => PlayerScreen.fromMap(args));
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
  final Set<int> _visitedTabs = {0};
  final GlobalKey<HomeScreenState> _homeKey = GlobalKey<HomeScreenState>();
  final GlobalKey<SettingsScreenState> _settingsKey = GlobalKey<SettingsScreenState>();
  final ValueNotifier<({int watching, int completed, int watchlist})> _libraryCounts =
      ValueNotifier((watching: 0, completed: 0, watchlist: 0));

  bool? _lastIsTablet;

  @override
  void initState() {
    super.initState();
    _refreshLibraryCounts();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isTablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    if (_lastIsTablet != isTablet) {
      _lastIsTablet = isTablet;
      applyAppPreferredOrientations(isTablet: isTablet);
    }
  }

  @override
  void dispose() {
    _libraryCounts.dispose();
    super.dispose();
  }

  Future<void> _refreshLibraryCounts() async {
    final counts = await StorageService.instance.getLibraryCounts();
    if (mounted) _libraryCounts.value = counts;
  }

  void _openSettings() {
    if (MobileBreakpoints.isTablet(context)) {
      _onTabSelected(3);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    ).then((_) {
      _refreshLibraryCounts();
      _homeKey.currentState?.refreshLibraryState();
    });
  }

  void _onTabSelected(int index) {
    if (index == _currentIndex) return;
    if (index == 0) _homeKey.currentState?.refreshLibraryState();
    if (index == 3) _settingsKey.currentState?.loadCacheInfo();
    if (index == 2) _refreshLibraryCounts();
    setState(() {
      _visitedTabs.add(index);
      _currentIndex = index;
    });
  }

  static const _navItems = [
    (icon: Icons.home_outlined, activeIcon: Icons.home_filled, label: 'Home'),
    (icon: Icons.search_rounded, activeIcon: Icons.search_rounded, label: 'Search & Lists'),
    (icon: Icons.bookmark_outline_rounded, activeIcon: Icons.bookmark_rounded, label: 'Library'),
    (icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded, label: 'Settings'),
  ];

  Widget _buildSidebar(bool expanded) {
    return Container(
      decoration: const BoxDecoration(
        color: MobileTheme.rail,
        border: Border(right: BorderSide(color: MobileTheme.borderSubtle)),
      ),
      child: SafeArea(
        right: false,
        bottom: false,
        child: SizedBox(
          width: expanded ? 220 : 68,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 10, vertical: 16),
            child: Column(
            crossAxisAlignment: expanded ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              InkWell(
                onTap: () => _onTabSelected(0),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 0, vertical: 4),
                  child: Row(
                    mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: MobileTheme.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.movie_rounded, color: Colors.white, size: 18),
                      ),
                      if (expanded) ...[
                        const SizedBox(width: 10),
                        const Text(
                          'EzMv',
                          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              ...List.generate(_navItems.length, (i) {
                final item = _navItems[i];
                final active = _currentIndex == i;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    onTap: () => _onTabSelected(i),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: 44,
                      padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
                      decoration: BoxDecoration(
                        color: active ? MobileTheme.surfaceElevated : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
                        children: [
                          Icon(
                            active ? item.activeIcon : item.icon,
                            size: expanded ? 18 : 22,
                            color: active ? MobileTheme.accent : MobileTheme.textSecondary,
                          ),
                          if (expanded) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                item.label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                  color: active ? Colors.white : MobileTheme.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const Spacer(),
              if (expanded)
                ValueListenableBuilder<({int watching, int completed, int watchlist})>(
                  valueListenable: _libraryCounts,
                  builder: (_, counts, __) => Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: MobileTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: MobileTheme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Local Library',
                          style: TextStyle(color: MobileTheme.textBody, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${counts.watching} active · ${counts.watchlist} saved',
                          style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 11.5),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${counts.completed} watched',
                          style: const TextStyle(color: MobileTheme.textMuted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildMobileBottomBar() {
    return Container(
      decoration: const BoxDecoration(
        color: MobileTheme.rail,
        border: Border(top: BorderSide(color: MobileTheme.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 54,
          child: Row(
            children: List.generate(3, (i) {
              final item = _navItems[i];
              final selected = _currentIndex == i;
              final shortLabel = item.label.split(' ').first;
              return Expanded(
                child: InkWell(
                  onTap: () => _onTabSelected(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            selected ? item.activeIcon : item.icon,
                            size: 20,
                            color: selected ? MobileTheme.accent : MobileTheme.textSecondary,
                          ),
                          if (i == 2)
                            ValueListenableBuilder<({int watching, int completed, int watchlist})>(
                              valueListenable: _libraryCounts,
                              builder: (_, counts, __) => counts.watching > 0
                                  ? Positioned(
                                      top: -2,
                                      right: -5,
                                      child: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: MobileTheme.accent,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: MobileTheme.rail, width: 1.5),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? Colors.white : MobileTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MobileBreakpoints.isTablet(context);
    final isExpanded = MobileBreakpoints.isExpandedTablet(context);
    final safeIndex = (!isTablet && _currentIndex > 2) ? 0 : _currentIndex;

    final stack = IndexedStack(
      index: safeIndex,
      children: [
        HomeScreen(
          key: _homeKey,
          onOpenSettings: _openSettings,
          onOpenLibrary: () => _onTabSelected(2),
          onLibraryChanged: _refreshLibraryCounts,
        ),
        _visitedTabs.contains(1) ? const SearchScreen() : const SizedBox.shrink(),
        _visitedTabs.contains(2)
            ? LibraryScreen(
                onOpenSettings: _openSettings,
                onBrowseHome: () => _onTabSelected(0),
                onLibraryChanged: _refreshLibraryCounts,
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(3) ? SettingsScreen(key: _settingsKey) : const SizedBox.shrink(),
      ],
    );

    if (isTablet) {
      return Scaffold(
        body: Row(
          children: [
            _buildSidebar(isExpanded),
            Expanded(child: stack),
          ],
        ),
      );
    }

    return Scaffold(
      body: stack,
      bottomNavigationBar: _buildMobileBottomBar(),
    );
  }
}
