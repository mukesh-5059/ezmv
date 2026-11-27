import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/movie_lane.dart';

class ActorScreen extends StatefulWidget {
  final int tmdbId;
  final String actorName;
  final String? profilePath;

  const ActorScreen({
    super.key,
    required this.tmdbId,
    required this.actorName,
    this.profilePath,
  });

  @override
  State<ActorScreen> createState() => _ActorScreenState();
}

class _ActorScreenState extends State<ActorScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  ActorProfile? _profile;
  bool _isBioExpanded = false;
  bool _isFavorite = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final isFav = await StorageService.instance.isActorFavorite(widget.tmdbId);
    if (mounted) setState(() => _isFavorite = isFav);

    try {
      final profile = await ApiClient.instance.getActorProfile(widget.tmdbId);
      if (mounted) {
        setState(() {
          _profile = profile;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load details: $e';
        });
      }
    }
  }

  Future<void> _toggleFavorite() async {
    final next = await StorageService.instance.toggleFavoriteActor(widget.tmdbId);
    if (mounted) {
      setState(() => _isFavorite = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(next ? 'Added to favorite actors' : 'Removed from favorite actors'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final actorName = _profile?.name ?? widget.actorName;
    final profileUrl = _profile?.profileUrl ??
        (widget.profilePath != null && widget.profilePath!.isNotEmpty
            ? (widget.profilePath!.startsWith('http')
                ? widget.profilePath!
                : 'https://image.tmdb.org/t/p/w185${widget.profilePath}')
            : '');

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            title: Text(actorName),
            backgroundColor: MobileTheme.background,
            actions: [
              IconButton(
                icon: Icon(
                  _isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: _isFavorite ? Colors.amber : Colors.white70,
                ),
                onPressed: _toggleFavorite,
                tooltip: _isFavorite ? 'Unfavorite Actor' : 'Favorite Actor',
              ),
            ],
          ),
          if (_isLoading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(color: MobileTheme.accent),
              ),
            )
          else if (_errorMessage != null)
            SliverFillRemaining(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Colors.white38, size: 48),
                    const SizedBox(height: 12),
                    Text(_errorMessage!, style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _loadProfile,
                      style: FilledButton.styleFrom(backgroundColor: MobileTheme.accent),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 46,
                      backgroundColor: MobileTheme.surfaceElevated,
                      backgroundImage: profileUrl.isNotEmpty ? NetworkImage(profileUrl) : null,
                      child: profileUrl.isEmpty
                          ? const Icon(Icons.person_rounded, size: 40, color: Colors.white38)
                          : null,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _profile!.name,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Actor',
                            style: TextStyle(
                              color: MobileTheme.accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_profile!.biography.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: InkWell(
                    onTap: () => setState(() => _isBioExpanded = !_isBioExpanded),
                    borderRadius: BorderRadius.circular(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _profile!.biography,
                          maxLines: _isBioExpanded ? null : 4,
                          overflow: _isBioExpanded ? null : TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _isBioExpanded ? 'Show less' : 'Read more',
                          style: const TextStyle(
                            color: MobileTheme.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            if (_profile!.popular.isNotEmpty)
              SliverToBoxAdapter(
                child: MovieLane(
                  title: 'Popular Works',
                  movies: _profile!.popular,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            if (_profile!.recent.isNotEmpty)
              SliverToBoxAdapter(
                child: MovieLane(
                  title: 'Recent Releases',
                  movies: _profile!.recent,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ],
      ),
    );
  }
}
