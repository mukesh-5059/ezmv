import 'tv_episode.dart';

class TvSeason {
  final int seasonNumber;
  final String name;
  final int episodeCount;
  final List<TvEpisode> episodes;
  final String? searchTitle;
  final int? anilistId;
  final int? malId;
  final int? kitsuId;
  final bool isContinuous;

  const TvSeason({
    required this.seasonNumber,
    required this.name,
    required this.episodeCount,
    this.episodes = const [],
    this.searchTitle,
    this.anilistId,
    this.malId,
    this.kitsuId,
    this.isContinuous = false,
  });

  factory TvSeason.fromJson(Map<String, dynamic> json) {
    final rawEpisodes = json['episodes'] as List? ?? [];
    return TvSeason(
      seasonNumber: (json['season_number'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      episodeCount: (json['episode_count'] as num?)?.toInt() ?? rawEpisodes.length,
      episodes: rawEpisodes
          .map((e) => TvEpisode.fromJson(e as Map<String, dynamic>))
          .toList(),
      searchTitle: json['search_title'] as String?,
      anilistId: (json['anilist_id'] as num?)?.toInt(),
      malId: (json['mal_id'] as num?)?.toInt(),
      kitsuId: (json['kitsu_id'] as num?)?.toInt(),
      isContinuous: json['is_continuous'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'season_number': seasonNumber,
    'name': name,
    'episode_count': episodeCount,
    'episodes': episodes.map((e) => e.toJson()).toList(),
    if (searchTitle != null) 'search_title': searchTitle,
    if (anilistId != null) 'anilist_id': anilistId,
    if (malId != null) 'mal_id': malId,
    if (kitsuId != null) 'kitsu_id': kitsuId,
    if (isContinuous) 'is_continuous': true,
  };
}
