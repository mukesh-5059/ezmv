import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../screens/details_screen.dart';

class MovieCard extends StatelessWidget {
  final MovieSummary movie;
  final double width;
  final double height;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDetailsClosed;
  final double? progress;
  final String? episodeTag;
  final String? subtitle;
  final bool isWatched;

  const MovieCard({
    super.key,
    required this.movie,
    this.width = 140,
    this.height = 210,
    this.onTap,
    this.onLongPress,
    this.onDetailsClosed,
    this.progress,
    this.episodeTag,
    this.subtitle,
    this.isWatched = false,
  });

  @override
  Widget build(BuildContext context) {
    final isSeasonEntry = movie.traktType == 'season' && movie.seasonNumber != null;
    final isEpisodeEntry = movie.traktType == 'episode' && movie.episodeNumber != null;
    final scopePill = isEpisodeEntry
        ? (movie.seasonNumber != null
            ? 'S${movie.seasonNumber} · E${movie.episodeNumber}'
            : 'E${movie.episodeNumber}')
        : (isSeasonEntry ? 'S${movie.seasonNumber}' : null);

    final primaryTitle = isEpisodeEntry
        ? ((movie.episodeTitle?.trim().isNotEmpty == true)
            ? movie.episodeTitle!.trim()
            : 'Episode ${movie.episodeNumber}')
        : isSeasonEntry
            ? (movie.seasonNumber == 0 ? 'Specials' : 'Season ${movie.seasonNumber}')
            : movie.title;

    final fallbackSub = (isSeasonEntry || isEpisodeEntry)
        ? movie.title
        : [
            movie.year,
            movie.isTv ? 'Series' : 'Movie',
          ].where((s) => s.isNotEmpty).join(' · ');

    final displaySub = subtitle ??
        (episodeTag != null && episodeTag!.isNotEmpty
            ? (movie.year.isNotEmpty ? '${movie.year} · $episodeTag' : episodeTag!)
            : fallbackSub);

    final hasProgress = progress != null && progress! > 0;
    final cacheW = width.isFinite ? (width * MediaQuery.devicePixelRatioOf(context)).round().clamp(120, 360) : 360;

    return RepaintBoundary(
      child: SizedBox(
        width: width,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onLongPress: onLongPress,
          onTap: onTap ??
              () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DetailsScreen(movie: movie)),
                );
                onDetailsClosed?.call();
              },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: MobileTheme.borderSubtle),
                  color: MobileTheme.surface,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        movie.posterUrl.isNotEmpty
                            ? Image.network(
                                movie.posterUrl,
                                fit: BoxFit.cover,
                                cacheWidth: cacheW,
                                errorBuilder: (_, __, ___) => _buildPlaceholder(primaryTitle),
                              )
                            : _buildPlaceholder(primaryTitle),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        height: 48,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                MobileTheme.background.withValues(alpha: 0.88),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (movie.ratingScore > 0)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: MobileTheme.background.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, color: MobileTheme.accent, size: 12),
                                const SizedBox(width: 3),
                                Text(
                                  movie.formattedRating,
                                  style: const TextStyle(
                                    color: MobileTheme.textBody,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (isWatched)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: const BoxDecoration(
                              color: MobileTheme.accent,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.check_rounded, color: Colors.white, size: 13),
                          ),
                        )
                      else if (episodeTag != null && episodeTag!.isNotEmpty)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: MobileTheme.accent.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              episodeTag!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      if (scopePill != null)
                        Positioned(
                          bottom: hasProgress ? 10 : 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: MobileTheme.background.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                            ),
                            child: Text(
                              scopePill,
                              style: const TextStyle(
                                color: MobileTheme.textBody,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      if (hasProgress)
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: LinearProgressIndicator(
                            value: progress!.clamp(0.04, 1.0),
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
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    primaryTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: MobileTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    displaySub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: MobileTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(String label) {
    return Container(
      color: MobileTheme.surface,
      padding: const EdgeInsets.all(10),
      child: Center(
        child: Text(
          label,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: MobileTheme.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
