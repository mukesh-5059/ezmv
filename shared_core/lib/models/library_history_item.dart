import 'continue_watching_entry.dart';
import 'genre.dart';
import 'movie_details.dart';
import 'movie_summary.dart';

enum LibraryMediaState {
  none,
  watching,
  caughtUp,
  completed;

  static LibraryMediaState fromString(String? value) {
    switch (value) {
      case 'watching':
        return LibraryMediaState.watching;
      case 'caught_up':
        return LibraryMediaState.caughtUp;
      case 'completed':
        return LibraryMediaState.completed;
      default:
        return LibraryMediaState.none;
    }
  }

  String get storageValue {
    switch (this) {
      case LibraryMediaState.none:
        return 'none';
      case LibraryMediaState.watching:
        return 'watching';
      case LibraryMediaState.caughtUp:
        return 'caught_up';
      case LibraryMediaState.completed:
        return 'completed';
    }
  }
}

class EpisodeProgressRecord {
  final int season;
  final int episode;
  final int positionMs;
  final int durationMs;
  final bool isCompleted;
  final DateTime updatedAt;

  const EpisodeProgressRecord({
    required this.season,
    required this.episode,
    required this.positionMs,
    required this.durationMs,
    required this.isCompleted,
    required this.updatedAt,
  });

  double get progress => durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;
}

class LibraryHistoryItem {
  final String mediaKey;
  final String imdbId;
  final int? tmdbId;
  final String mediaType;
  final String title;
  final String? posterPath;
  final String? backdropPath;
  final String? overview;
  final String? releaseDate;
  final double? ratingScore;
  final int? voteCount;
  final List<String> genres;
  final String? originalLanguage;
  final String? seriesStatus;
  final bool isOngoing;
  final List<SeasonSummary> seasons;
  final LibraryMediaState state;
  final int? activeSeason;
  final int? activeEpisode;
  final int activePositionMs;
  final int activeDurationMs;
  final int? lastWatchedSeason;
  final int? lastWatchedEpisode;
  final int completedEpisodesCount;
  final DateTime updatedAt;

  const LibraryHistoryItem({
    required this.mediaKey,
    required this.imdbId,
    this.tmdbId,
    required this.mediaType,
    required this.title,
    this.posterPath,
    this.backdropPath,
    this.overview,
    this.releaseDate,
    this.ratingScore,
    this.voteCount,
    this.genres = const [],
    this.originalLanguage,
    this.seriesStatus,
    this.isOngoing = false,
    this.seasons = const [],
    required this.state,
    this.activeSeason,
    this.activeEpisode,
    this.activePositionMs = 0,
    this.activeDurationMs = 0,
    this.lastWatchedSeason,
    this.lastWatchedEpisode,
    this.completedEpisodesCount = 0,
    required this.updatedAt,
  });

  bool get isTv => mediaType == 'tv';
  bool get isMovie => mediaType == 'movie';

  double get activeProgress =>
      activeDurationMs > 0 ? (activePositionMs / activeDurationMs).clamp(0.0, 1.0) : 0.0;

  bool get isUpNext => isTv && state == LibraryMediaState.watching && activePositionMs == 0;

  String get posterUrl {
    if (posterPath == null || posterPath!.isEmpty) return '';
    if (posterPath!.startsWith('http')) return posterPath!;
    return 'https://image.tmdb.org/t/p/w185$posterPath';
  }

  MovieSummary toMovieSummary() => MovieSummary(
        imdbId: imdbId,
        tmdbId: tmdbId,
        title: title,
        overview: overview ?? '',
        releaseDate: releaseDate ?? '',
        posterPath: posterPath ?? '',
        backdropPath: backdropPath ?? '',
        ratingScore: ratingScore ?? 0.0,
        voteCount: voteCount ?? 0,
        mediaType: mediaType,
        genres: genres
            .map((g) => Genre(slug: g.toLowerCase().replaceAll(' ', '-'), name: g))
            .toList(),
        originalLanguage: originalLanguage,
      );

  ContinueWatchingEntry toContinueWatchingEntry() => ContinueWatchingEntry(
        imdbId: imdbId,
        tmdbId: tmdbId,
        title: title,
        posterPath: posterPath,
        backdropPath: backdropPath,
        mediaType: mediaType,
        season: activeSeason ?? lastWatchedSeason,
        episode: activeEpisode ?? lastWatchedEpisode,
        positionMs: activePositionMs,
        durationMs: activeDurationMs,
        updatedAt: updatedAt,
        overview: overview,
        releaseDate: releaseDate,
        ratingScore: ratingScore,
        voteCount: voteCount,
        genres: genres,
        originalLanguage: originalLanguage,
      );
}
