import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../screens/actor_screen.dart';

class ActorLane extends StatelessWidget {
  final String title;
  final List<ActorSummary> actors;

  const ActorLane({
    super.key,
    required this.title,
    required this.actors,
  });

  @override
  Widget build(BuildContext context) {
    if (actors.isEmpty) return const SizedBox.shrink();

    final isTablet = MobileBreakpoints.isTablet(context);
    final size = isTablet ? 104.0 : 80.0;
    final hPad = isTablet ? 24.0 : 14.0;
    final gap = isTablet ? 16.0 : 12.0;

    final cacheW = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(120, 400);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 10),
          child: Text(
            title,
            style: TextStyle(
              fontSize: isTablet ? 18 : 16,
              fontWeight: FontWeight.bold,
              color: MobileTheme.textPrimary,
            ),
          ),
        ),
        SizedBox(
          height: size + 36,
          child: ListView.builder(
            padding: EdgeInsets.only(left: hPad, right: (hPad - gap).clamp(0.0, hPad)),
            scrollDirection: Axis.horizontal,
            scrollCacheExtent: const ScrollCacheExtent.pixels(400),
            itemExtent: size + gap,
            itemCount: actors.length,
            itemBuilder: (context, index) {
              final actor = actors[index];
              return Padding(
                padding: EdgeInsets.only(right: gap),
                child: RepaintBoundary(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ActorScreen(
                            tmdbId: actor.tmdbId,
                            actorName: actor.name,
                            profilePath: actor.profilePath,
                          ),
                        ),
                      );
                    },
                    child: Column(
                      children: [
                        Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: MobileTheme.surface,
                            border: Border.all(color: MobileTheme.borderSubtle),
                          ),
                          child: ClipOval(
                            child: actor.profileUrl.isNotEmpty
                                ? Image.network(
                                    actor.profileUrl,
                                    fit: BoxFit.cover,
                                    cacheWidth: cacheW,
                                    errorBuilder: (_, __, ___) => const Icon(
                                      Icons.person_rounded,
                                      color: MobileTheme.textMuted,
                                      size: 30,
                                    ),
                                  )
                                : const Icon(Icons.person_rounded, color: MobileTheme.textMuted, size: 30),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          actor.name,
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: MobileTheme.textBody,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
