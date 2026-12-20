import 'package:flutter/material.dart';
import 'package:shared_core/shared_core.dart';
import '../theme.dart';
import '../screens/actor_screen.dart';

class CastCarousel extends StatelessWidget {
  final List<CastMember> cast;

  const CastCarousel({super.key, required this.cast});

  @override
  Widget build(BuildContext context) {
    if (cast.isEmpty) return const SizedBox.shrink();

    final cacheW = (80 * MediaQuery.devicePixelRatioOf(context)).round().clamp(120, 320);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Cast',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: MobileTheme.textBody,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 138,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            scrollCacheExtent: const ScrollCacheExtent.pixels(400),
            itemExtent: 94,
            itemCount: cast.length,
            itemBuilder: (context, index) {
              final member = cast[index];
              return Padding(
                padding: const EdgeInsets.only(right: 14),
                child: RepaintBoundary(
                  child: GestureDetector(
                    onTap: () {
                      if (member.id <= 0) return;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ActorScreen(
                            tmdbId: member.id,
                            actorName: member.name,
                            profilePath: member.profilePath,
                          ),
                        ),
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 80,
                          height: 96,
                          decoration: BoxDecoration(
                            color: MobileTheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: MobileTheme.borderSubtle),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: member.profileUrl.isNotEmpty
                              ? Image.network(
                                  member.profileUrl,
                                  fit: BoxFit.cover,
                                  cacheWidth: cacheW,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.person_outline_rounded,
                                    color: MobileTheme.textMuted,
                                    size: 24,
                                  ),
                                )
                              : const Icon(
                                  Icons.person_outline_rounded,
                                  color: MobileTheme.textMuted,
                                  size: 24,
                                ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          member.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: MobileTheme.textPrimary,
                          ),
                        ),
                        if (member.character.isNotEmpty)
                          Text(
                            member.character,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: MobileTheme.textSecondary,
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
