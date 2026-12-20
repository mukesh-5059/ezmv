import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../widgets/movie_grid.dart';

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
  bool _showPopular = true;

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
    final isTablet = MobileBreakpoints.isTablet(context);
    final hPad = isTablet ? 24.0 : 14.0;
    final actorName = _profile?.name ?? widget.actorName;
    final profileUrl = _profile?.profileUrl ??
        (widget.profilePath != null && widget.profilePath!.isNotEmpty
            ? (widget.profilePath!.startsWith('http')
                ? widget.profilePath!
                : 'https://image.tmdb.org/t/p/w185${widget.profilePath}')
            : '');

    final popularList = _profile?.popular ?? const <MovieSummary>[];
    final recentList = _profile?.recent ?? const <MovieSummary>[];
    final activeList = _showPopular ? popularList : recentList;

    return Scaffold(
      backgroundColor: MobileTheme.background,
      appBar: AppBar(
        title: Text(actorName, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: MobileTheme.accent))
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline_rounded, color: MobileTheme.textMuted, size: 46),
                        const SizedBox(height: 12),
                        Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: MobileTheme.textBody)),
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
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: isTablet ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: isTablet ? 132 : 80,
                                  height: isTablet ? 132 : 80,
                                  decoration: BoxDecoration(
                                    color: MobileTheme.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: MobileTheme.borderSubtle),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(15),
                                    child: profileUrl.isNotEmpty
                                        ? Image.network(
                                            profileUrl,
                                            fit: BoxFit.cover,
                                            cacheWidth: ((isTablet ? 132 : 80) * MediaQuery.devicePixelRatioOf(context)).round().clamp(160, 500),
                                            errorBuilder: (_, __, ___) => const Icon(Icons.person_rounded, size: 36, color: MobileTheme.textMuted),
                                          )
                                        : const Icon(Icons.person_rounded, size: 36, color: MobileTheme.textMuted),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 10,
                                        runSpacing: 8,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            actorName,
                                            style: TextStyle(
                                              fontSize: isTablet ? 26 : 20,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                          InkWell(
                                            onTap: _toggleFavorite,
                                            borderRadius: BorderRadius.circular(8),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: _isFavorite
                                                    ? MobileTheme.accent.withValues(alpha: 0.15)
                                                    : MobileTheme.surface,
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: _isFavorite ? MobileTheme.accent : MobileTheme.borderStrong,
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    _isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                                    size: 14,
                                                    color: _isFavorite ? MobileTheme.accent : MobileTheme.textBody,
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    _isFavorite ? 'Favorited' : 'Favorite',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w600,
                                                      color: _isFavorite ? MobileTheme.accent : MobileTheme.textBody,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (isTablet && (_profile?.biography.isNotEmpty ?? false)) ...[
                                        const SizedBox(height: 10),
                                        Text(
                                          _profile!.biography,
                                          maxLines: 4,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 13.5, height: 1.45),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (!isTablet && (_profile?.biography.isNotEmpty ?? false)) ...[
                              const SizedBox(height: 12),
                              GestureDetector(
                                onTap: () => setState(() => _isBioExpanded = !_isBioExpanded),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _profile!.biography,
                                      maxLines: _isBioExpanded ? null : 3,
                                      overflow: _isBioExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                                      style: const TextStyle(color: MobileTheme.textSecondary, fontSize: 13, height: 1.45),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _isBioExpanded ? 'Show less' : 'Read more',
                                      style: const TextStyle(color: MobileTheme.textBody, fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: MobileTheme.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: MobileTheme.borderSubtle),
                              ),
                              child: isTablet
                                  ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _tabBtn('Popular (${popularList.length})', true),
                                        const SizedBox(width: 4),
                                        _tabBtn('Recent (${recentList.length})', false),
                                      ],
                                    )
                                  : Row(
                                      children: [
                                        Expanded(child: _tabBtn('Popular (${popularList.length})', true)),
                                        const SizedBox(width: 4),
                                        Expanded(child: _tabBtn('Recent (${recentList.length})', false)),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverMovieGrid(movies: activeList, padding: EdgeInsets.symmetric(horizontal: hPad)),
                    const SliverToBoxAdapter(child: SizedBox(height: 28)),
                  ],
                ),
    );
  }

  Widget _tabBtn(String label, bool popular) {
    final active = _showPopular == popular;
    return InkWell(
      onTap: () => setState(() => _showPopular = popular),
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
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
