import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../models/continue_watching_entry.dart';
import '../models/library_history_item.dart';
import '../models/movie_details.dart';
import '../models/movie_summary.dart';
import '../models/stream_source.dart';
import '../models/subtitle_track.dart';
import '../models/trakt_list_summary.dart';
import '../models/tv_season.dart';
import 'library_database.dart';

class SavedSubtitlePreference {
  final SubtitleTrack? track;
  final bool isOff;
  final double delaySeconds;

  const SavedSubtitlePreference({
    this.track,
    this.isOff = false,
    this.delaySeconds = 0.0,
  });
}

class CachedStreamsRecord {
  final List<StreamSource> streams;
  final int currentBatch;
  final int totalBatches;
  final DateTime createdAt;
  final DateTime expiresAt;

  const CachedStreamsRecord({
    required this.streams,
    required this.currentBatch,
    required this.totalBatches,
    required this.createdAt,
    required this.expiresAt,
  });
}

class AppStorageBreakdown {
  final int databaseBytes;
  final int historyLibraryBytes;
  final int streamCacheBytes;
  final int scraperScriptBytes;
  final int prefsBytes;
  final int tempCacheBytes;
  final int appFilesBytes;
  final int cachedStreamTitles;
  final int cachedScriptCount;
  final int historyCount;

  const AppStorageBreakdown({
    required this.databaseBytes,
    required this.historyLibraryBytes,
    required this.streamCacheBytes,
    required this.scraperScriptBytes,
    required this.prefsBytes,
    required this.tempCacheBytes,
    required this.appFilesBytes,
    required this.cachedStreamTitles,
    required this.cachedScriptCount,
    required this.historyCount,
  });

  int get totalCacheBytes => streamCacheBytes + scraperScriptBytes + tempCacheBytes;
  int get totalDiskBytes => databaseBytes + prefsBytes + tempCacheBytes + appFilesBytes;
}

class StorageService {
  static final StorageService instance = StorageService();

  static const String _subtitleFontSizeKey = 'subtitle_font_size';
  static const String _apiBaseUrlKey = 'api_base_url';

  final SharedPreferences? _prefs;
  final LibraryDatabase _database = LibraryDatabase();

  final Set<String> _completedIds = {};
  final Set<String> _completedEpisodes = {};
  bool _completedCacheLoaded = false;

  StorageService([this._prefs]);

  Future<SharedPreferences> get _instance async =>
      _prefs ?? await SharedPreferences.getInstance();

  Future<Database> get _db async =>
      _database.open(prefs: await _instance);

  // --- IDENTITY & CACHE HELPERS ---

  Future<Map<String, Object?>?> _findMediaRow(
    DatabaseExecutor db, {
    required String imdbId,
    int? tmdbId,
    String? mediaType,
  }) async {
    final whereParts = <String>[];
    final args = <Object?>[];
    if (imdbId.isNotEmpty) {
      whereParts.add('imdb_id = ?');
      args.add(imdbId);
    }
    if (tmdbId != null && tmdbId > 0) {
      whereParts.add('tmdb_id = ?');
      args.add(tmdbId);
    }
    if (whereParts.isEmpty) return null;

    final typeClause = mediaType != null ? ' AND media_type = ?' : '';
    if (mediaType != null) args.add(mediaType);

    final rows = await db.query(
      'media_items',
      where: '(${whereParts.join(' OR ')})$typeClause',
      whereArgs: args,
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    return rows.isNotEmpty ? rows.first : null;
  }

  Future<({String key, Map<String, Object?>? existing})> _resolveOrMergeMediaRow(
    Database db, {
    required String mediaType,
    required String imdbId,
    int? tmdbId,
    Map<String, Object?>? existingRow,
  }) async {
    final canonicalKey = LibraryDatabase.buildMediaKey(mediaType, imdbId, tmdbId);
    final existing = existingRow ??
        await _findMediaRow(
          db,
          imdbId: imdbId,
          tmdbId: tmdbId,
          mediaType: mediaType,
        );
    if (existing == null) return (key: canonicalKey, existing: null);

    final existingKey = existing['media_key'] as String;
    if (existingKey == canonicalKey || imdbId.isEmpty) return (key: existingKey, existing: existing);

    // Upgrade a tmdb-only key to canonical imdb key while preserving episode rows
    await db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE OR IGNORE episode_progress SET media_key = ? WHERE media_key = ?',
        [canonicalKey, existingKey],
      );
      await txn.delete('episode_progress', where: 'media_key = ?', whereArgs: [existingKey]);
      await txn.update(
        'media_items',
        {'media_key': canonicalKey, 'imdb_id': imdbId},
        where: 'media_key = ?',
        whereArgs: [existingKey],
      );
    });
    return (key: canonicalKey, existing: existing);
  }

  List<SeasonSummary> _decodeSeasons(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final list = json.decode(raw) as List? ?? const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(SeasonSummary.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Map<int, List<int>> _decodeReleasedMap(Object? raw) {
    if (raw is! String || raw.isEmpty) return {};
    try {
      final decoded = json.decode(raw) as Map<String, dynamic>? ?? {};
      final result = <int, List<int>>{};
      for (final entry in decoded.entries) {
        final sNum = int.tryParse(entry.key);
        if (sNum == null || entry.value is! List) continue;
        result[sNum] = (entry.value as List)
            .map((e) => (e as num).toInt())
            .toList()
          ..sort();
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  List<String> _decodeGenres(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      return (json.decode(raw) as List? ?? const [])
          .map((e) => e.toString())
          .toList();
    } catch (_) {
      return const [];
    }
  }

  LibraryHistoryItem _rowToHistoryItem(
    Map<String, Object?> row, {
    int completedEpisodesCount = 0,
  }) {
    return LibraryHistoryItem(
      mediaKey: row['media_key'] as String,
      imdbId: row['imdb_id'] as String? ?? '',
      tmdbId: (row['tmdb_id'] as num?)?.toInt(),
      mediaType: row['media_type'] as String? ?? 'movie',
      title: row['title'] as String? ?? '',
      posterPath: row['poster_path'] as String?,
      backdropPath: row['backdrop_path'] as String?,
      overview: row['overview'] as String?,
      releaseDate: row['release_date'] as String?,
      ratingScore: (row['rating_score'] as num?)?.toDouble(),
      voteCount: (row['vote_count'] as num?)?.toInt(),
      genres: _decodeGenres(row['genres_json']),
      originalLanguage: row['original_language'] as String?,
      seriesStatus: row['series_status'] as String?,
      isOngoing: ((row['is_ongoing'] as num?)?.toInt() ?? 0) == 1,
      seasons: _decodeSeasons(row['seasons_json']),
      state: LibraryMediaState.fromString(row['library_state'] as String?),
      activeSeason: (row['active_season'] as num?)?.toInt(),
      activeEpisode: (row['active_episode'] as num?)?.toInt(),
      activePositionMs: (row['active_position_ms'] as num?)?.toInt() ?? 0,
      activeDurationMs: (row['active_duration_ms'] as num?)?.toInt() ?? 0,
      lastWatchedSeason: (row['last_watched_season'] as num?)?.toInt(),
      lastWatchedEpisode: (row['last_watched_episode'] as num?)?.toInt(),
      completedEpisodesCount: completedEpisodesCount,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (row['updated_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  // --- COMPLETED WATCHING CACHE & SYNC ACCESS ---

  Future<void> ensureCompletedLoaded() async {
    if (_completedCacheLoaded) return;
    await _refreshCompletedCache();
    _completedCacheLoaded = true;
  }

  Future<void> _refreshCompletedCache() async {
    final db = await _db;
    _completedIds.clear();
    _completedEpisodes.clear();

    final mediaRows = await db.query(
      'media_items',
      columns: ['media_key', 'imdb_id', 'media_type', 'library_state'],
      where: 'library_state = ?',
      whereArgs: ['completed'],
    );
    final keyToImdb = <String, String>{};
    for (final row in mediaRows) {
      final imdbId = row['imdb_id'] as String? ?? '';
      if (imdbId.isNotEmpty) {
        _completedIds.add(imdbId);
        keyToImdb[row['media_key'] as String] = imdbId;
      }
    }

    final allTvRows = await db.query(
      'media_items',
      columns: ['media_key', 'imdb_id'],
      where: 'media_type = ? AND imdb_id != ?',
      whereArgs: ['tv', ''],
    );
    for (final row in allTvRows) {
      keyToImdb[row['media_key'] as String] = row['imdb_id'] as String;
    }

    final epRows = await db.query(
      'episode_progress',
      columns: ['media_key', 'season', 'episode'],
      where: 'is_completed = 1',
    );
    for (final ep in epRows) {
      final imdbId = keyToImdb[ep['media_key'] as String];
      if (imdbId == null || imdbId.isEmpty) continue;
      final s = (ep['season'] as num?)?.toInt();
      final e = (ep['episode'] as num?)?.toInt();
      if (s != null && e != null) {
        _completedEpisodes.add('$imdbId:$s:$e');
      }
    }
  }

  bool isCompletedSync(String? imdbId) {
    if (imdbId == null || imdbId.isEmpty) return false;
    return _completedIds.contains(imdbId);
  }

  bool isEpisodeCompletedSync(String? imdbId, int? season, int? episode) {
    if (imdbId == null || imdbId.isEmpty || season == null || episode == null) {
      return false;
    }
    return _completedEpisodes.contains('$imdbId:$season:$episode');
  }

  Future<List<ContinueWatchingEntry>> getCompletedWatching() async {
    final db = await _db;
    final rows = await db.query(
      'media_items',
      where: 'library_state = ?',
      whereArgs: ['completed'],
      orderBy: 'updated_at DESC',
    );
    return rows.map((r) => _rowToHistoryItem(r).toContinueWatchingEntry()).toList();
  }

  ({int season, int episode})? _findNextReleasedEpisode({
    required List<SeasonSummary> seasons,
    required Map<int, List<int>> releasedMap,
    required Set<String> completedSet,
    int? afterSeason,
    int? afterEpisode,
  }) {
    final regularSeasons = seasons
        .where((s) => s.seasonNumber > 0 && s.episodeCount > 0)
        .toList()
      ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));

    if (regularSeasons.isEmpty) {
      // No season metadata cached: only advance within known releasedMap if available
      if (afterSeason != null && releasedMap.containsKey(afterSeason)) {
        final nextInSame = releasedMap[afterSeason]!
            .where((ep) => ep > (afterEpisode ?? 0) && !completedSet.contains('$afterSeason:$ep'))
            .toList();
        if (nextInSame.isNotEmpty) {
          return (season: afterSeason, episode: nextInSame.first);
        }
      }
      return null;
    }

    final startSeason = afterSeason ?? regularSeasons.first.seasonNumber;
    final startEp = afterEpisode ?? 0;

    for (final s in regularSeasons) {
      if (s.seasonNumber < startSeason) continue;
      final minEp = s.seasonNumber == startSeason ? startEp + 1 : 1;

      if (releasedMap.containsKey(s.seasonNumber)) {
        final releasedEps = releasedMap[s.seasonNumber]!;
        for (final epNum in releasedEps) {
          if (epNum >= minEp && !completedSet.contains('${s.seasonNumber}:$epNum')) {
            return (season: s.seasonNumber, episode: epNum);
          }
        }
      } else {
        for (int epNum = minEp; epNum <= s.episodeCount; epNum++) {
          if (!completedSet.contains('${s.seasonNumber}:$epNum')) {
            return (season: s.seasonNumber, episode: epNum);
          }
        }
      }
    }
    return null;
  }

  Future<Set<String>> _getCompletedEpisodeKeys(Database db, String mediaKey) async {
    final rows = await db.query(
      'episode_progress',
      columns: ['season', 'episode'],
      where: 'media_key = ? AND is_completed = 1',
      whereArgs: [mediaKey],
    );
    return rows
        .map((r) => '${(r['season'] as num).toInt()}:${(r['episode'] as num).toInt()}')
        .toSet();
  }

  Future<void> markCompleted(
    ContinueWatchingEntry entry, {
    List<SeasonSummary>? seasons,
    String? seriesStatus,
    bool? isOngoing,
  }) async {
    final db = await _db;
    final resolved = await _resolveOrMergeMediaRow(
      db,
      mediaType: entry.mediaType,
      imdbId: entry.imdbId,
      tmdbId: entry.tmdbId,
    );
    final key = resolved.key;
    final nowMs = entry.updatedAt.millisecondsSinceEpoch;
    final existing = resolved.existing;

    if (!entry.isTv) {
      await db.insert(
        'media_items',
        {
          'media_key': key,
          'imdb_id': entry.imdbId.isNotEmpty ? entry.imdbId : (existing?['imdb_id'] ?? ''),
          'tmdb_id': entry.tmdbId ?? existing?['tmdb_id'],
          'media_type': 'movie',
          'title': entry.title,
          'poster_path': entry.posterPath ?? existing?['poster_path'],
          'backdrop_path': entry.backdropPath ?? existing?['backdrop_path'],
          'overview': entry.overview ?? existing?['overview'],
          'release_date': entry.releaseDate ?? existing?['release_date'],
          'rating_score': entry.ratingScore ?? existing?['rating_score'],
          'vote_count': entry.voteCount ?? existing?['vote_count'],
          'genres_json': entry.genres != null ? json.encode(entry.genres) : existing?['genres_json'],
          'original_language': entry.originalLanguage ?? existing?['original_language'],
          'library_state': 'completed',
          'active_season': null,
          'active_episode': null,
          'active_position_ms': entry.durationMs,
          'active_duration_ms': entry.durationMs,
          'updated_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (entry.imdbId.isNotEmpty) _completedIds.add(entry.imdbId);
      return;
    }

    // TV Episode completion + auto-advance to N+1 / Caught Up / Completed
    final seasonNum = entry.season ?? 1;
    final epNum = entry.episode ?? 1;

    await db.insert(
      'episode_progress',
      {
        'media_key': key,
        'season': seasonNum,
        'episode': epNum,
        'position_ms': entry.durationMs,
        'duration_ms': entry.durationMs,
        'is_completed': 1,
        'updated_at': nowMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (entry.imdbId.isNotEmpty) {
      _completedEpisodes.add('${entry.imdbId}:$seasonNum:$epNum');
    }

    final effectiveSeasons = (seasons != null && seasons.isNotEmpty)
        ? seasons
        : _decodeSeasons(existing?['seasons_json']);
    final effectiveOngoing =
        isOngoing ?? (((existing?['is_ongoing'] as num?)?.toInt() ?? 0) == 1);
    final effectiveStatus = seriesStatus ?? existing?['series_status'] as String?;
    final releasedMap = _decodeReleasedMap(existing?['released_episodes_json']);
    final completedSet = await _getCompletedEpisodeKeys(db, key);

    final nextEp = _findNextReleasedEpisode(
      seasons: effectiveSeasons,
      releasedMap: releasedMap,
      completedSet: completedSet,
      afterSeason: seasonNum,
      afterEpisode: epNum,
    );

    final String nextState;
    int? activeSeason;
    int? activeEpisode;
    int activePosMs = 0;
    int activeDurMs = 0;

    if (nextEp != null) {
      nextState = 'watching';
      activeSeason = nextEp.season;
      activeEpisode = nextEp.episode;
      final existingNextEp = await db.query(
        'episode_progress',
        where: 'media_key = ? AND season = ? AND episode = ?',
        whereArgs: [key, activeSeason, activeEpisode],
        limit: 1,
      );
      if (existingNextEp.isNotEmpty) {
        activePosMs = (existingNextEp.first['position_ms'] as num?)?.toInt() ?? 0;
        activeDurMs = (existingNextEp.first['duration_ms'] as num?)?.toInt() ?? 0;
      }
      if (entry.imdbId.isNotEmpty) _completedIds.remove(entry.imdbId);
    } else if (effectiveOngoing) {
      nextState = 'caught_up';
      if (entry.imdbId.isNotEmpty) _completedIds.remove(entry.imdbId);
    } else {
      nextState = 'completed';
      if (entry.imdbId.isNotEmpty) _completedIds.add(entry.imdbId);
    }

    await db.insert(
      'media_items',
      {
        'media_key': key,
        'imdb_id': entry.imdbId.isNotEmpty ? entry.imdbId : (existing?['imdb_id'] ?? ''),
        'tmdb_id': entry.tmdbId ?? existing?['tmdb_id'],
        'media_type': 'tv',
        'title': entry.title,
        'poster_path': entry.posterPath ?? existing?['poster_path'],
        'backdrop_path': entry.backdropPath ?? existing?['backdrop_path'],
        'overview': entry.overview ?? existing?['overview'],
        'release_date': entry.releaseDate ?? existing?['release_date'],
        'rating_score': entry.ratingScore ?? existing?['rating_score'],
        'vote_count': entry.voteCount ?? existing?['vote_count'],
        'genres_json': entry.genres != null ? json.encode(entry.genres) : existing?['genres_json'],
        'original_language': entry.originalLanguage ?? existing?['original_language'],
        'series_status': effectiveStatus,
        'is_ongoing': effectiveOngoing ? 1 : 0,
        'seasons_json': effectiveSeasons.isNotEmpty
            ? json.encode(effectiveSeasons.map((s) => s.toJson()).toList())
            : existing?['seasons_json'],
        'released_episodes_json': existing?['released_episodes_json'],
        'library_state': nextState,
        'active_season': activeSeason,
        'active_episode': activeEpisode,
        'active_position_ms': activePosMs,
        'active_duration_ms': activeDurMs,
        'last_watched_season': seasonNum,
        'last_watched_episode': epNum,
        'updated_at': nowMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> syncSeriesMetadata(MovieDetails details, {TvSeason? loadedSeason}) async {
    if (!details.isTv) return;
    final db = await _db;
    final existing = await _findMediaRow(
      db,
      imdbId: details.imdbId,
      tmdbId: details.tmdbId,
      mediaType: 'tv',
    );
    if (existing == null) return;

    final key = (await _resolveOrMergeMediaRow(
      db,
      mediaType: 'tv',
      imdbId: details.imdbId,
      tmdbId: details.tmdbId,
      existingRow: existing,
    ))
        .key;

    final releasedMap = _decodeReleasedMap(existing['released_episodes_json']);
    if (loadedSeason != null) {
      releasedMap[loadedSeason.seasonNumber] = loadedSeason.episodes
          .where((ep) => !ep.isUpcoming)
          .map((ep) => ep.episodeNumber)
          .toList()
        ..sort();
    }

    final effectiveSeasons = details.seasons.isNotEmpty
        ? details.seasons
        : _decodeSeasons(existing['seasons_json']);
    final currentState = LibraryMediaState.fromString(existing['library_state'] as String?);
    final activeSeason = (existing['active_season'] as num?)?.toInt();
    final activeEpisode = (existing['active_episode'] as num?)?.toInt();
    final lastS = (existing['last_watched_season'] as num?)?.toInt();
    final lastE = (existing['last_watched_episode'] as num?)?.toInt();

    var nextState = currentState;
    var nextActiveS = activeSeason;
    var nextActiveE = activeEpisode;
    var nextActivePos = (existing['active_position_ms'] as num?)?.toInt() ?? 0;
    var nextActiveDur = (existing['active_duration_ms'] as num?)?.toInt() ?? 0;

    final completedSet = await _getCompletedEpisodeKeys(db, key);

    if (currentState == LibraryMediaState.watching &&
        loadedSeason != null &&
        activeSeason == loadedSeason.seasonNumber &&
        activeEpisode != null) {
      final isUpcoming = loadedSeason.episodes.any(
        (ep) => ep.episodeNumber == activeEpisode && ep.isUpcoming,
      );
      if (isUpcoming) {
        final nextEp = _findNextReleasedEpisode(
          seasons: effectiveSeasons,
          releasedMap: releasedMap,
          completedSet: completedSet,
          afterSeason: lastS,
          afterEpisode: lastE,
        );
        if (nextEp != null) {
          nextActiveS = nextEp.season;
          nextActiveE = nextEp.episode;
          nextActivePos = 0;
          nextActiveDur = 0;
        } else {
          nextState = details.isOngoing
              ? LibraryMediaState.caughtUp
              : LibraryMediaState.completed;
          nextActiveS = null;
          nextActiveE = null;
          nextActivePos = 0;
          nextActiveDur = 0;
        }
      }
    } else if (currentState == LibraryMediaState.caughtUp ||
        currentState == LibraryMediaState.completed) {
      final nextEp = _findNextReleasedEpisode(
        seasons: effectiveSeasons,
        releasedMap: releasedMap,
        completedSet: completedSet,
        afterSeason: lastS,
        afterEpisode: lastE,
      );
      if (nextEp != null) {
        nextState = LibraryMediaState.watching;
        nextActiveS = nextEp.season;
        nextActiveE = nextEp.episode;
        nextActivePos = 0;
        nextActiveDur = 0;
      } else {
        nextState = details.isOngoing
            ? LibraryMediaState.caughtUp
            : LibraryMediaState.completed;
      }
    }

    await db.update(
      'media_items',
      {
        'imdb_id': details.imdbId.isNotEmpty ? details.imdbId : (existing['imdb_id'] ?? ''),
        'tmdb_id': details.tmdbId ?? existing['tmdb_id'],
        'title': details.title.isNotEmpty ? details.title : (existing['title'] ?? ''),
        'poster_path': details.posterPath.isNotEmpty ? details.posterPath : existing['poster_path'],
        'backdrop_path': details.backdropPath.isNotEmpty ? details.backdropPath : existing['backdrop_path'],
        'series_status': details.status,
        'is_ongoing': details.isOngoing ? 1 : 0,
        'seasons_json': effectiveSeasons.isNotEmpty
            ? json.encode(effectiveSeasons.map((s) => s.toJson()).toList())
            : existing['seasons_json'],
        'released_episodes_json': json.encode(
          releasedMap.map((k, v) => MapEntry(k.toString(), v)),
        ),
        'library_state': nextState.storageValue,
        'active_season': nextActiveS,
        'active_episode': nextActiveE,
        'active_position_ms': nextActivePos,
        'active_duration_ms': nextActiveDur,
      },
      where: 'media_key = ?',
      whereArgs: [key],
    );

    if (details.imdbId.isNotEmpty) {
      if (nextState == LibraryMediaState.completed) {
        _completedIds.add(details.imdbId);
      } else {
        _completedIds.remove(details.imdbId);
      }
    }
  }

  Future<void> markSeriesCompleted(String imdbId, ContinueWatchingEntry entry) async {
    await markCompleted(entry, isOngoing: false);
  }

  Future<void> removeCompleted(String imdbId) async {
    await removeCompletedByIds(imdbId);
  }

  Future<void> removeCompletedByIds(String imdbId, {int? tmdbId, String? mediaType}) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return;
    final db = await _db;
    final row = await _findMediaRow(
      db,
      imdbId: imdbId,
      tmdbId: tmdbId,
      mediaType: mediaType,
    );
    if (row == null) return;
    final key = row['media_key'] as String;
    final effectiveImdb = row['imdb_id'] as String? ?? imdbId;
    await db.delete('episode_progress', where: 'media_key = ?', whereArgs: [key]);
    await db.delete('media_items', where: 'media_key = ?', whereArgs: [key]);
    if (effectiveImdb.isNotEmpty) {
      _completedIds.remove(effectiveImdb);
      _completedEpisodes.removeWhere((k) => k.startsWith('$effectiveImdb:'));
    }
  }

  Future<void> _recomputeSeriesAfterEpisodeMutation(
    Database db, {
    required String mediaKey,
    required String imdbId,
    required List<SeasonSummary> seasons,
    required Map<int, List<int>> releasedMap,
    required bool isOngoing,
    int? preferredActiveSeason,
    int? preferredActiveEpisode,
  }) async {
    final completedSet = await _getCompletedEpisodeKeys(db, mediaKey);
    final inProgressRows = await db.query(
      'episode_progress',
      where: 'media_key = ? AND is_completed = 0 AND position_ms >= 10000',
      whereArgs: [mediaKey],
      orderBy: 'updated_at DESC',
      limit: 1,
    );

    String nextState;
    int? activeSeason;
    int? activeEpisode;
    int activePosMs = 0;
    int activeDurMs = 0;
    int? lastS;
    int? lastE;

    final latestCompleted = await db.query(
      'episode_progress',
      where: 'media_key = ? AND is_completed = 1',
      whereArgs: [mediaKey],
      orderBy: 'season DESC, episode DESC',
      limit: 1,
    );
    if (latestCompleted.isNotEmpty) {
      lastS = (latestCompleted.first['season'] as num).toInt();
      lastE = (latestCompleted.first['episode'] as num).toInt();
    }

    if (completedSet.isEmpty && inProgressRows.isEmpty) {
      nextState = 'none';
    } else if (preferredActiveSeason != null && preferredActiveEpisode != null) {
      nextState = 'watching';
      activeSeason = preferredActiveSeason;
      activeEpisode = preferredActiveEpisode;
    } else if (inProgressRows.isNotEmpty) {
      nextState = 'watching';
      activeSeason = (inProgressRows.first['season'] as num).toInt();
      activeEpisode = (inProgressRows.first['episode'] as num).toInt();
      activePosMs = (inProgressRows.first['position_ms'] as num?)?.toInt() ?? 0;
      activeDurMs = (inProgressRows.first['duration_ms'] as num?)?.toInt() ?? 0;
    } else {
      final nextEp = _findNextReleasedEpisode(
        seasons: seasons,
        releasedMap: releasedMap,
        completedSet: completedSet,
        afterSeason: lastS,
        afterEpisode: lastE,
      ) ??
          _findNextReleasedEpisode(
            seasons: seasons,
            releasedMap: releasedMap,
            completedSet: completedSet,
          );
      if (nextEp != null) {
        nextState = 'watching';
        activeSeason = nextEp.season;
        activeEpisode = nextEp.episode;
      } else {
        nextState = isOngoing ? 'caught_up' : 'completed';
      }
    }

    await db.update(
      'media_items',
      {
        'library_state': nextState,
        'active_season': activeSeason,
        'active_episode': activeEpisode,
        'active_position_ms': activePosMs,
        'active_duration_ms': activeDurMs,
        'last_watched_season': lastS,
        'last_watched_episode': lastE,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'media_key = ?',
      whereArgs: [mediaKey],
    );

    if (imdbId.isNotEmpty) {
      if (nextState == 'completed') {
        _completedIds.add(imdbId);
      } else {
        _completedIds.remove(imdbId);
      }
    }
  }

  Future<void> setEpisodeWatched(
    MovieSummary series, {
    required int season,
    required int episode,
    required bool watched,
    List<SeasonSummary>? seasons,
    String? seriesStatus,
    bool? isOngoing,
    int? durationMs,
  }) async {
    if (watched) {
      final dur = durationMs ?? 45 * 60000;
      await markCompleted(
        ContinueWatchingEntry(
          imdbId: series.imdbId,
          tmdbId: series.tmdbId,
          title: series.title,
          posterPath: series.posterPath,
          backdropPath: series.backdropPath,
          mediaType: 'tv',
          season: season,
          episode: episode,
          positionMs: dur,
          durationMs: dur,
          updatedAt: DateTime.now(),
          overview: series.overview,
          releaseDate: series.releaseDate,
          ratingScore: series.ratingScore,
          voteCount: series.voteCount,
          genres: series.genres.map((g) => g.name).toList(),
          originalLanguage: series.originalLanguage,
        ),
        seasons: seasons,
        seriesStatus: seriesStatus,
        isOngoing: isOngoing,
      );
      return;
    }

    final db = await _db;
    final existing = await _findMediaRow(
      db,
      imdbId: series.imdbId,
      tmdbId: series.tmdbId,
      mediaType: 'tv',
    );
    if (existing == null) return;
    final key = existing['media_key'] as String;
    final effectiveImdb = (existing['imdb_id'] as String?)?.isNotEmpty == true
        ? existing['imdb_id'] as String
        : series.imdbId;

    await db.delete(
      'episode_progress',
      where: 'media_key = ? AND season = ? AND episode = ?',
      whereArgs: [key, season, episode],
    );
    if (effectiveImdb.isNotEmpty) {
      _completedEpisodes.remove('$effectiveImdb:$season:$episode');
    }

    final effectiveSeasons = (seasons != null && seasons.isNotEmpty)
        ? seasons
        : _decodeSeasons(existing['seasons_json']);
    final effectiveOngoing =
        isOngoing ?? (((existing['is_ongoing'] as num?)?.toInt() ?? 0) == 1);
    final releasedMap = _decodeReleasedMap(existing['released_episodes_json']);

    await _recomputeSeriesAfterEpisodeMutation(
      db,
      mediaKey: key,
      imdbId: effectiveImdb,
      seasons: effectiveSeasons,
      releasedMap: releasedMap,
      isOngoing: effectiveOngoing,
      preferredActiveSeason: season,
      preferredActiveEpisode: episode,
    );
  }

  Future<void> setSeasonWatched(
    MovieSummary series, {
    required TvSeason season,
    required bool watched,
    List<SeasonSummary>? seasons,
    String? seriesStatus,
    bool? isOngoing,
  }) async {
    final db = await _db;
    final resolved = await _resolveOrMergeMediaRow(
      db,
      mediaType: 'tv',
      imdbId: series.imdbId,
      tmdbId: series.tmdbId,
    );
    final key = resolved.key;
    final existing = resolved.existing;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final effectiveImdb = series.imdbId.isNotEmpty
        ? series.imdbId
        : (existing?['imdb_id'] as String? ?? '');
    final effectiveSeasons = (seasons != null && seasons.isNotEmpty)
        ? seasons
        : _decodeSeasons(existing?['seasons_json']);
    final effectiveOngoing =
        isOngoing ?? (((existing?['is_ongoing'] as num?)?.toInt() ?? 0) == 1);
    final effectiveStatus = seriesStatus ?? existing?['series_status'] as String?;
    final releasedMap = _decodeReleasedMap(existing?['released_episodes_json']);
    releasedMap[season.seasonNumber] = season.episodes
        .where((ep) => !ep.isUpcoming)
        .map((ep) => ep.episodeNumber)
        .toList()
      ..sort();

    if (existing == null && !watched) return;

    await db.transaction((txn) async {
      if (existing == null) {
        await txn.insert(
          'media_items',
          {
            'media_key': key,
            'imdb_id': effectiveImdb,
            'tmdb_id': series.tmdbId,
            'media_type': 'tv',
            'title': series.title,
            'poster_path': series.posterPath,
            'backdrop_path': series.backdropPath,
            'overview': series.overview,
            'release_date': series.releaseDate,
            'rating_score': series.ratingScore,
            'vote_count': series.voteCount,
            'genres_json': json.encode(series.genres.map((g) => g.name).toList()),
            'original_language': series.originalLanguage,
            'series_status': effectiveStatus,
            'is_ongoing': effectiveOngoing ? 1 : 0,
            'seasons_json': effectiveSeasons.isNotEmpty
                ? json.encode(effectiveSeasons.map((s) => s.toJson()).toList())
                : null,
            'released_episodes_json': json.encode(
              releasedMap.map((k, v) => MapEntry(k.toString(), v)),
            ),
            'library_state': 'watching',
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        await txn.update(
          'media_items',
          {
            'series_status': effectiveStatus,
            'is_ongoing': effectiveOngoing ? 1 : 0,
            if (effectiveSeasons.isNotEmpty)
              'seasons_json': json.encode(effectiveSeasons.map((s) => s.toJson()).toList()),
            'released_episodes_json': json.encode(
              releasedMap.map((k, v) => MapEntry(k.toString(), v)),
            ),
          },
          where: 'media_key = ?',
          whereArgs: [key],
        );
      }

      if (watched) {
        for (final ep in season.episodes) {
          if (ep.isUpcoming) continue;
          final dur = (ep.runtime ?? 45) * 60000;
          await txn.insert(
            'episode_progress',
            {
              'media_key': key,
              'season': season.seasonNumber,
              'episode': ep.episodeNumber,
              'position_ms': dur,
              'duration_ms': dur,
              'is_completed': 1,
              'updated_at': nowMs,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          if (effectiveImdb.isNotEmpty) {
            _completedEpisodes.add('$effectiveImdb:${season.seasonNumber}:${ep.episodeNumber}');
          }
        }
      } else {
        await txn.delete(
          'episode_progress',
          where: 'media_key = ? AND season = ?',
          whereArgs: [key, season.seasonNumber],
        );
        if (effectiveImdb.isNotEmpty) {
          _completedEpisodes.removeWhere(
            (k) => k.startsWith('$effectiveImdb:${season.seasonNumber}:'),
          );
        }
      }
    });

    final firstReleasedInSeason = releasedMap[season.seasonNumber]?.firstOrNull;
    await _recomputeSeriesAfterEpisodeMutation(
      db,
      mediaKey: key,
      imdbId: effectiveImdb,
      seasons: effectiveSeasons,
      releasedMap: releasedMap,
      isOngoing: effectiveOngoing,
      preferredActiveSeason: !watched && firstReleasedInSeason != null ? season.seasonNumber : null,
      preferredActiveEpisode: !watched ? firstReleasedInSeason : null,
    );
  }

  Future<void> setMediaWatched(
    MovieSummary media, {
    required bool watched,
    List<SeasonSummary>? seasons,
    String? seriesStatus,
    bool? isOngoing,
  }) async {
    if (!watched) {
      await removeCompletedByIds(
        media.imdbId,
        tmdbId: media.tmdbId,
        mediaType: media.mediaType,
      );
      return;
    }

    if (!media.isTv) {
      final dur = (media.runtime ?? 90) * 60000;
      await markCompleted(
        ContinueWatchingEntry(
          imdbId: media.imdbId,
          tmdbId: media.tmdbId,
          title: media.title,
          posterPath: media.posterPath,
          backdropPath: media.backdropPath,
          mediaType: 'movie',
          positionMs: dur,
          durationMs: dur,
          updatedAt: DateTime.now(),
          overview: media.overview,
          releaseDate: media.releaseDate,
          ratingScore: media.ratingScore,
          voteCount: media.voteCount,
          genres: media.genres.map((g) => g.name).toList(),
          originalLanguage: media.originalLanguage,
        ),
      );
      return;
    }

    final db = await _db;
    final resolved = await _resolveOrMergeMediaRow(
      db,
      mediaType: 'tv',
      imdbId: media.imdbId,
      tmdbId: media.tmdbId,
    );
    final key = resolved.key;
    final existing = resolved.existing;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final effectiveImdb = media.imdbId.isNotEmpty
        ? media.imdbId
        : (existing?['imdb_id'] as String? ?? '');
    final effectiveSeasons = (seasons != null && seasons.isNotEmpty)
        ? seasons
        : _decodeSeasons(existing?['seasons_json']);
    final effectiveOngoing =
        isOngoing ?? (((existing?['is_ongoing'] as num?)?.toInt() ?? 0) == 1);
    final effectiveStatus = seriesStatus ?? existing?['series_status'] as String?;
    final releasedMap = _decodeReleasedMap(existing?['released_episodes_json']);

    int? lastS;
    int? lastE;

    await db.transaction((txn) async {
      final regularSeasons = effectiveSeasons
          .where((s) => s.seasonNumber > 0 && s.episodeCount > 0)
          .toList()
        ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));

      for (final s in regularSeasons) {
        final eps = releasedMap.containsKey(s.seasonNumber)
            ? releasedMap[s.seasonNumber]!
            : List<int>.generate(s.episodeCount, (i) => i + 1);
        for (final epNum in eps) {
          await txn.insert(
            'episode_progress',
            {
              'media_key': key,
              'season': s.seasonNumber,
              'episode': epNum,
              'position_ms': 45 * 60000,
              'duration_ms': 45 * 60000,
              'is_completed': 1,
              'updated_at': nowMs,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          if (effectiveImdb.isNotEmpty) {
            _completedEpisodes.add('$effectiveImdb:${s.seasonNumber}:$epNum');
          }
          lastS = s.seasonNumber;
          lastE = epNum;
        }
      }

      final state = effectiveOngoing ? 'caught_up' : 'completed';
      await txn.insert(
        'media_items',
        {
          'media_key': key,
          'imdb_id': effectiveImdb,
          'tmdb_id': media.tmdbId ?? existing?['tmdb_id'],
          'media_type': 'tv',
          'title': media.title,
          'poster_path': media.posterPath.isNotEmpty ? media.posterPath : existing?['poster_path'],
          'backdrop_path': media.backdropPath.isNotEmpty ? media.backdropPath : existing?['backdrop_path'],
          'overview': media.overview.isNotEmpty ? media.overview : existing?['overview'],
          'release_date': media.releaseDate.isNotEmpty ? media.releaseDate : existing?['release_date'],
          'rating_score': media.ratingScore > 0 ? media.ratingScore : existing?['rating_score'],
          'vote_count': media.voteCount > 0 ? media.voteCount : existing?['vote_count'],
          'genres_json': media.genres.isNotEmpty
              ? json.encode(media.genres.map((g) => g.name).toList())
              : existing?['genres_json'],
          'original_language': media.originalLanguage ?? existing?['original_language'],
          'series_status': effectiveStatus,
          'is_ongoing': effectiveOngoing ? 1 : 0,
          'seasons_json': effectiveSeasons.isNotEmpty
              ? json.encode(effectiveSeasons.map((s) => s.toJson()).toList())
              : existing?['seasons_json'],
          'released_episodes_json': existing?['released_episodes_json'],
          'library_state': state,
          'active_season': null,
          'active_episode': null,
          'active_position_ms': 0,
          'active_duration_ms': 0,
          'last_watched_season': lastS ?? existing?['last_watched_season'],
          'last_watched_episode': lastE ?? existing?['last_watched_episode'],
          'updated_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      if (effectiveImdb.isNotEmpty) {
        if (state == 'completed') {
          _completedIds.add(effectiveImdb);
        } else {
          _completedIds.remove(effectiveImdb);
        }
      }
    });
  }

  Future<void> clearCompletedWatching() async {
    final db = await _db;
    final rows = await db.query(
      'media_items',
      columns: ['media_key'],
      where: 'library_state IN (?, ?)',
      whereArgs: ['completed', 'caught_up'],
    );
    for (final row in rows) {
      final key = row['media_key'] as String;
      await db.delete('episode_progress', where: 'media_key = ?', whereArgs: [key]);
      await db.delete('media_items', where: 'media_key = ?', whereArgs: [key]);
    }
    _completedIds.clear();
    _completedEpisodes.clear();
    await _refreshCompletedCache();
  }

  Future<void> clearAllHistory() async {
    final db = await _db;
    await db.delete('episode_progress');
    await db.delete('media_items');
    _completedIds.clear();
    _completedEpisodes.clear();
  }

  // --- CONTINUE WATCHING & EPISODE PROGRESS ---

  Future<List<ContinueWatchingEntry>> getContinueWatching() async {
    final db = await _db;
    final rows = await db.query(
      'media_items',
      where: 'library_state = ?',
      whereArgs: ['watching'],
      orderBy: 'updated_at DESC',
    );
    return rows.map((r) => _rowToHistoryItem(r).toContinueWatchingEntry()).toList();
  }

  Future<ContinueWatchingEntry?> getContinueWatchingEntry(
    String imdbId, {
    int? tmdbId,
  }) async {
    final db = await _db;
    final row = await _findMediaRow(db, imdbId: imdbId, tmdbId: tmdbId);
    if (row == null) return null;
    if (row['library_state'] != 'watching') return null;
    return _rowToHistoryItem(row).toContinueWatchingEntry();
  }

  Future<EpisodeProgressRecord?> getEpisodeProgress(
    String imdbId, {
    int? tmdbId,
    required int season,
    required int episode,
  }) async {
    final db = await _db;
    final row = await _findMediaRow(db, imdbId: imdbId, tmdbId: tmdbId, mediaType: 'tv');
    if (row == null) return null;
    final key = row['media_key'] as String;
    final epRows = await db.query(
      'episode_progress',
      where: 'media_key = ? AND season = ? AND episode = ?',
      whereArgs: [key, season, episode],
      limit: 1,
    );
    if (epRows.isEmpty) return null;
    final ep = epRows.first;
    return EpisodeProgressRecord(
      season: (ep['season'] as num).toInt(),
      episode: (ep['episode'] as num).toInt(),
      positionMs: (ep['position_ms'] as num?)?.toInt() ?? 0,
      durationMs: (ep['duration_ms'] as num?)?.toInt() ?? 0,
      isCompleted: ((ep['is_completed'] as num?)?.toInt() ?? 0) == 1,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (ep['updated_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  Future<Map<String, EpisodeProgressRecord>> getShowEpisodeProgressMap(
    String imdbId, {
    int? tmdbId,
  }) async {
    final db = await _db;
    final row = await _findMediaRow(db, imdbId: imdbId, tmdbId: tmdbId, mediaType: 'tv');
    if (row == null) return {};
    final key = row['media_key'] as String;
    final epRows = await db.query(
      'episode_progress',
      where: 'media_key = ?',
      whereArgs: [key],
    );
    final result = <String, EpisodeProgressRecord>{};
    for (final ep in epRows) {
      final s = (ep['season'] as num).toInt();
      final e = (ep['episode'] as num).toInt();
      result['$s:$e'] = EpisodeProgressRecord(
        season: s,
        episode: e,
        positionMs: (ep['position_ms'] as num?)?.toInt() ?? 0,
        durationMs: (ep['duration_ms'] as num?)?.toInt() ?? 0,
        isCompleted: ((ep['is_completed'] as num?)?.toInt() ?? 0) == 1,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (ep['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return result;
  }

  Future<void> saveContinueWatching(ContinueWatchingEntry entry) async {
    final db = await _db;
    final resolved = await _resolveOrMergeMediaRow(
      db,
      mediaType: entry.mediaType,
      imdbId: entry.imdbId,
      tmdbId: entry.tmdbId,
    );
    final key = resolved.key;
    final existing = resolved.existing;
    final nowMs = entry.updatedAt.millisecondsSinceEpoch;

    if (entry.isTv && entry.season != null && entry.episode != null) {
      await db.insert(
        'episode_progress',
        {
          'media_key': key,
          'season': entry.season!,
          'episode': entry.episode!,
          'position_ms': entry.positionMs,
          'duration_ms': entry.durationMs,
          'is_completed': entry.isCompleted ? 1 : 0,
          'updated_at': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await db.insert(
      'media_items',
      {
        'media_key': key,
        'imdb_id': entry.imdbId.isNotEmpty ? entry.imdbId : (existing?['imdb_id'] ?? ''),
        'tmdb_id': entry.tmdbId ?? existing?['tmdb_id'],
        'media_type': entry.mediaType,
        'title': entry.title,
        'poster_path': entry.posterPath ?? existing?['poster_path'],
        'backdrop_path': entry.backdropPath ?? existing?['backdrop_path'],
        'overview': entry.overview ?? existing?['overview'],
        'release_date': entry.releaseDate ?? existing?['release_date'],
        'rating_score': entry.ratingScore ?? existing?['rating_score'],
        'vote_count': entry.voteCount ?? existing?['vote_count'],
        'genres_json': entry.genres != null ? json.encode(entry.genres) : existing?['genres_json'],
        'original_language': entry.originalLanguage ?? existing?['original_language'],
        'series_status': existing?['series_status'],
        'is_ongoing': existing?['is_ongoing'] ?? 0,
        'seasons_json': existing?['seasons_json'],
        'released_episodes_json': existing?['released_episodes_json'],
        'library_state': 'watching',
        'active_season': entry.season,
        'active_episode': entry.episode,
        'active_position_ms': entry.positionMs,
        'active_duration_ms': entry.durationMs,
        'last_watched_season': entry.season ?? existing?['last_watched_season'],
        'last_watched_episode': entry.episode ?? existing?['last_watched_episode'],
        'updated_at': nowMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeContinueWatching(String imdbId, {int? tmdbId, String? mediaType}) async {
    final db = await _db;
    final row = await _findMediaRow(db, imdbId: imdbId, tmdbId: tmdbId, mediaType: mediaType);
    if (row == null) return;
    final key = row['media_key'] as String;
    if (row['library_state'] == 'watching') {
      await db.update(
        'media_items',
        {
          'library_state': 'none',
          'active_position_ms': 0,
          'active_duration_ms': 0,
        },
        where: 'media_key = ?',
        whereArgs: [key],
      );
      final s = row['active_season'];
      final e = row['active_episode'];
      if (s != null && e != null) {
        await db.update(
          'episode_progress',
          {'position_ms': 0, 'duration_ms': 0},
          where: 'media_key = ? AND season = ? AND episode = ? AND is_completed = 0',
          whereArgs: [key, s, e],
        );
      }
    }
  }

  Future<void> clearContinueWatching() async {
    final db = await _db;
    await db.update(
      'media_items',
      {
        'library_state': 'none',
        'active_position_ms': 0,
        'active_duration_ms': 0,
      },
      where: 'library_state = ?',
      whereArgs: ['watching'],
    );
  }

  // --- LIBRARY HISTORY ---

  Future<LibraryHistoryItem?> getLibraryItem(
    String imdbId, {
    int? tmdbId,
    String? mediaType,
  }) async {
    final db = await _db;
    final row = await _findMediaRow(
      db,
      imdbId: imdbId,
      tmdbId: tmdbId,
      mediaType: mediaType,
    );
    if (row == null) return null;
    final key = row['media_key'] as String;
    final countRes = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM episode_progress WHERE media_key = ? AND is_completed = 1',
        [key],
      ),
    );
    return _rowToHistoryItem(row, completedEpisodesCount: countRes ?? 0);
  }

  Future<List<LibraryHistoryItem>> getLibraryHistory({
    String? mediaType,
    LibraryMediaState? state,
  }) async {
    final db = await _db;
    final whereParts = <String>["library_state != 'none'"];
    final args = <Object?>[];

    if (mediaType != null && mediaType.isNotEmpty) {
      whereParts.add('media_type = ?');
      args.add(mediaType);
    }
    if (state != null && state != LibraryMediaState.none) {
      whereParts.add('library_state = ?');
      args.add(state.storageValue);
    }

    final rows = await db.query(
      'media_items',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'updated_at DESC',
    );

    final countRows = await db.rawQuery(
      'SELECT media_key, COUNT(*) AS cnt FROM episode_progress WHERE is_completed = 1 GROUP BY media_key',
    );
    final counts = <String, int>{};
    for (final cr in countRows) {
      counts[cr['media_key'] as String] = (cr['cnt'] as num?)?.toInt() ?? 0;
    }

    return rows
        .map((r) => _rowToHistoryItem(
              r,
              completedEpisodesCount: counts[r['media_key'] as String] ?? 0,
            ))
        .toList();
  }

  static bool isMovieWatched(MovieSummary movie, Set<String> watchedKeys) {
    final ids = <String>[
      if (movie.tmdbId != null && movie.tmdbId! > 0) '${movie.tmdbId}',
      if (movie.imdbId.isNotEmpty) movie.imdbId,
    ];
    if (ids.isEmpty) return false;
    if (movie.traktType == 'episode' && movie.seasonNumber != null && movie.episodeNumber != null) {
      return ids.any((id) => watchedKeys.contains('tv:$id:s${movie.seasonNumber}:e${movie.episodeNumber}'));
    }
    if (movie.traktType == 'season' && movie.seasonNumber != null) {
      return ids.any((id) => watchedKeys.contains('tv:$id:s${movie.seasonNumber}'));
    }
    return ids.any((id) => watchedKeys.contains('${movie.mediaType}:$id'));
  }

  Future<Set<String>> getWatchedKeys() async {
    final db = await _db;
    final rows = await db.query(
      'media_items',
      where: "library_state != 'none'",
    );
    final epRows = await db.query(
      'episode_progress',
      columns: ['media_key', 'season', 'episode'],
      where: 'is_completed = 1',
    );

    final completedByMedia = <String, Map<int, Set<int>>>{};
    for (final ep in epRows) {
      final key = ep['media_key'] as String? ?? '';
      final sNum = (ep['season'] as num?)?.toInt();
      final eNum = (ep['episode'] as num?)?.toInt();
      if (key.isEmpty || sNum == null || eNum == null) continue;
      completedByMedia.putIfAbsent(key, () => {}).putIfAbsent(sNum, () => <int>{}).add(eNum);
    }

    final keys = <String>{};
    for (final r in rows) {
      final mediaKey = r['media_key'] as String? ?? '';
      final mediaType = r['media_type'] as String? ?? 'movie';
      final tmdbId = (r['tmdb_id'] as num?)?.toInt();
      final imdbId = r['imdb_id'] as String? ?? '';
      final ids = <String>[
        if (tmdbId != null && tmdbId > 0) '$tmdbId',
        if (imdbId.isNotEmpty) imdbId,
      ];
      if (ids.isEmpty) continue;

      final state = LibraryMediaState.fromString(r['library_state'] as String?);
      final isWholeDone = state == LibraryMediaState.completed || state == LibraryMediaState.caughtUp;
      if (isWholeDone) {
        for (final id in ids) keys.add('$mediaType:$id');
      }
      if (mediaType != 'tv') continue;

      final bySeason = completedByMedia[mediaKey];
      if (bySeason != null) {
        for (final entry in bySeason.entries) {
          for (final epNum in entry.value) {
            for (final id in ids) keys.add('tv:$id:s${entry.key}:e$epNum');
          }
        }
      }

      final seasons = _decodeSeasons(r['seasons_json']);
      final releasedMap = _decodeReleasedMap(r['released_episodes_json']);
      final seasonNums = <int>{
        if (bySeason != null) ...bySeason.keys,
        for (final s in seasons) s.seasonNumber,
      };

      for (final sNum in seasonNums) {
        final epSet = bySeason?[sNum];
        final released = releasedMap[sNum];
        SeasonSummary? seasonMeta;
        for (final s in seasons) {
          if (s.seasonNumber == sNum) {
            seasonMeta = s;
            break;
          }
        }
        var seasonDone = false;
        if (released != null && released.isNotEmpty) {
          seasonDone = epSet != null && released.every((epNum) => epSet.contains(epNum));
        } else if (seasonMeta != null && seasonMeta.episodeCount > 0) {
          seasonDone = epSet != null && epSet.length >= seasonMeta.episodeCount;
        } else if (isWholeDone && sNum > 0) {
          seasonDone = true;
        }
        if (seasonDone) {
          for (final id in ids) keys.add('tv:$id:s$sNum');
        }
      }
    }
    return keys;
  }

  Future<void> removeHistoryItem(String mediaKey) async {
    final db = await _db;
    final rows = await db.query(
      'media_items',
      columns: ['imdb_id'],
      where: 'media_key = ?',
      whereArgs: [mediaKey],
      limit: 1,
    );
    await db.delete('episode_progress', where: 'media_key = ?', whereArgs: [mediaKey]);
    await db.delete('media_items', where: 'media_key = ?', whereArgs: [mediaKey]);
    if (rows.isNotEmpty) {
      final imdbId = rows.first['imdb_id'] as String? ?? '';
      if (imdbId.isNotEmpty) {
        _completedIds.remove(imdbId);
        _completedEpisodes.removeWhere((k) => k.startsWith('$imdbId:'));
      }
    }
  }

  // --- FAVORITE ACTORS ---

  Future<Set<int>> getFavoriteActorIds() async {
    final db = await _db;
    final rows = await db.query('favorite_actors', columns: ['tmdb_id']);
    return rows.map((r) => (r['tmdb_id'] as num).toInt()).toSet();
  }

  Future<bool> isActorFavorite(int tmdbId) async {
    final db = await _db;
    final rows = await db.query(
      'favorite_actors',
      where: 'tmdb_id = ?',
      whereArgs: [tmdbId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> addFavoriteActor(int tmdbId) async {
    final db = await _db;
    await db.insert(
      'favorite_actors',
      {'tmdb_id': tmdbId, 'added_at': DateTime.now().millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeFavoriteActor(int tmdbId) async {
    final db = await _db;
    await db.delete('favorite_actors', where: 'tmdb_id = ?', whereArgs: [tmdbId]);
  }

  Future<bool> toggleFavoriteActor(int tmdbId) async {
    final isFav = await isActorFavorite(tmdbId);
    if (isFav) {
      await removeFavoriteActor(tmdbId);
      return false;
    } else {
      await addFavoriteActor(tmdbId);
      return true;
    }
  }

  // --- WATCHLIST ---

  Future<List<MovieSummary>> getWatchlist() async {
    final db = await _db;
    final rows = await db.query('watchlist', orderBy: 'added_at DESC');
    final result = <MovieSummary>[];
    for (final row in rows) {
      try {
        final decoded = json.decode(row['movie_json'] as String) as Map<String, dynamic>;
        result.add(MovieSummary.fromJson(decoded));
      } catch (_) {}
    }
    return result;
  }

  Future<({int watching, int completed, int watchlist})> getLibraryCounts() async {
    final db = await _db;
    final counts = await Future.wait([
      db.rawQuery("SELECT COUNT(*) AS c FROM media_items WHERE library_state = 'watching'"),
      db.rawQuery("SELECT COUNT(*) AS c FROM media_items WHERE library_state IN ('completed', 'caught_up')"),
      db.rawQuery('SELECT COUNT(*) AS c FROM watchlist'),
    ]);
    return (
      watching: (counts[0].first['c'] as num?)?.toInt() ?? 0,
      completed: (counts[1].first['c'] as num?)?.toInt() ?? 0,
      watchlist: (counts[2].first['c'] as num?)?.toInt() ?? 0,
    );
  }

  Future<bool> isWatchlisted(String imdbId, {int? tmdbId}) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return false;
    final db = await _db;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (imdbId.isNotEmpty) {
      whereParts.add('imdb_id = ?');
      args.add(imdbId);
    }
    if (tmdbId != null && tmdbId > 0) {
      whereParts.add('tmdb_id = ?');
      args.add(tmdbId);
    }
    final rows = await db.query(
      'watchlist',
      columns: ['media_key'],
      where: whereParts.join(' OR '),
      whereArgs: args,
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> addToWatchlist(MovieSummary movie) async {
    final db = await _db;
    final key = LibraryDatabase.buildMediaKey(movie.mediaType, movie.imdbId, movie.tmdbId);
    await removeFromWatchlist(movie.imdbId, tmdbId: movie.tmdbId);
    await db.insert(
      'watchlist',
      {
        'media_key': key,
        'imdb_id': movie.imdbId,
        'tmdb_id': movie.tmdbId,
        'media_type': movie.mediaType,
        'movie_json': json.encode(movie.toJson()),
        'added_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeFromWatchlist(String imdbId, {int? tmdbId}) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return;
    final db = await _db;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (imdbId.isNotEmpty) {
      whereParts.add('imdb_id = ?');
      args.add(imdbId);
    }
    if (tmdbId != null && tmdbId > 0) {
      whereParts.add('tmdb_id = ?');
      args.add(tmdbId);
    }
    await db.delete('watchlist', where: whereParts.join(' OR '), whereArgs: args);
  }

  Future<bool> toggleWatchlist(MovieSummary movie) async {
    final isPresent = await isWatchlisted(movie.imdbId, tmdbId: movie.tmdbId);
    if (isPresent) {
      await removeFromWatchlist(movie.imdbId, tmdbId: movie.tmdbId);
      return false;
    } else {
      await addToWatchlist(movie);
      return true;
    }
  }

  // --- STARRED LISTS ---

  Future<List<TraktListSummary>> getStarredLists() async {
    final db = await _db;
    final rows = await db.query('starred_lists', orderBy: 'added_at DESC');
    final result = <TraktListSummary>[];
    for (final row in rows) {
      try {
        final decoded = json.decode(row['list_json'] as String) as Map<String, dynamic>;
        result.add(TraktListSummary.fromJson(decoded));
      } catch (_) {}
    }
    return result;
  }

  Future<bool> isListStarred(int listId) async {
    final db = await _db;
    final rows = await db.query(
      'starred_lists',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [listId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> addStarredList(TraktListSummary listSummary) async {
    final db = await _db;
    await db.insert(
      'starred_lists',
      {
        'id': listSummary.id,
        'list_json': json.encode(listSummary.toJson()),
        'added_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeStarredList(int listId) async {
    final db = await _db;
    await db.delete('starred_lists', where: 'id = ?', whereArgs: [listId]);
  }

  Future<bool> toggleStarredList(TraktListSummary listSummary) async {
    final isPresent = await isListStarred(listSummary.id);
    if (isPresent) {
      await removeStarredList(listSummary.id);
      return false;
    } else {
      await addStarredList(listSummary);
      return true;
    }
  }

  // --- SUBTITLES & CONFIG (PREFS + LOCAL LIBRARY DB) ---

  Future<double> getSubtitleFontSize({double defaultSize = 22.0}) async {
    final prefs = await _instance;
    return prefs.getDouble(_subtitleFontSizeKey) ?? defaultSize;
  }

  Future<void> setSubtitleFontSize(double size) async {
    final prefs = await _instance;
    await prefs.setDouble(_subtitleFontSizeKey, size);
  }

  Future<SavedSubtitlePreference> getSavedSubtitlePreference(
    String imdbId, {
    int? tmdbId,
    String mediaType = 'movie',
    int? season,
    int? episode,
  }) async {
    final db = await _db;
    final prefKey = LibraryDatabase.buildSubtitlePrefKey(
      mediaType,
      imdbId,
      tmdbId,
      season: season,
      episode: episode,
    );
    final rows = await db.query(
      'subtitle_preferences',
      where: 'pref_key = ?',
      whereArgs: [prefKey],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final row = rows.first;
      final url = (row['track_url'] as String?)?.trim() ?? '';
      final isOff = ((row['is_off'] as num?)?.toInt() ?? 0) == 1;
      final delay = (row['delay_seconds'] as num?)?.toDouble() ?? 0.0;
      SubtitleTrack? track;
      if (url.isNotEmpty) {
        track = SubtitleTrack(
          name: (row['track_name'] as String?)?.isNotEmpty == true
              ? row['track_name'] as String
              : 'Saved Subtitle',
          language: (row['track_language'] as String?) ?? 'und',
          url: url,
          source: row['track_source'] as String?,
          format: SubtitleTrack.inferFormat(url),
        );
      }
      return SavedSubtitlePreference(track: track, isOff: isOff, delaySeconds: delay);
    }

    if (imdbId.isNotEmpty) {
      final prefs = await _instance;
      final legacyKey = mediaType == 'tv' && season != null && episode != null
          ? 'sub_delay_${imdbId}_s${season}e$episode'
          : 'sub_delay_$imdbId';
      final legacyDelay = prefs.getDouble(legacyKey);
      if (legacyDelay != null && legacyDelay != 0.0) {
        await setSubtitleDelay(
          imdbId,
          legacyDelay,
          tmdbId: tmdbId,
          mediaType: mediaType,
          season: season,
          episode: episode,
        );
        return SavedSubtitlePreference(delaySeconds: legacyDelay);
      }
    }

    return const SavedSubtitlePreference();
  }

  Future<void> setSavedSubtitleSelection(
    String imdbId, {
    int? tmdbId,
    String mediaType = 'movie',
    int? season,
    int? episode,
    SubtitleTrack? track,
    bool isOff = false,
  }) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return;
    final persistTrack = (track != null && track.isExternal && !track.isFromStream) ? track : null;
    final db = await _db;
    final mediaKey = LibraryDatabase.buildMediaKey(mediaType, imdbId, tmdbId);
    final prefKey = LibraryDatabase.buildSubtitlePrefKey(
      mediaType,
      imdbId,
      tmdbId,
      season: season,
      episode: episode,
    );
    final existing = await db.query(
      'subtitle_preferences',
      columns: ['delay_seconds'],
      where: 'pref_key = ?',
      whereArgs: [prefKey],
      limit: 1,
    );
    final existingDelay = existing.isNotEmpty
        ? ((existing.first['delay_seconds'] as num?)?.toDouble() ?? 0.0)
        : 0.0;

    await db.insert(
      'subtitle_preferences',
      {
        'pref_key': prefKey,
        'media_key': mediaKey,
        'season': mediaType == 'tv' ? season : null,
        'episode': mediaType == 'tv' ? episode : null,
        'track_url': persistTrack?.url,
        'track_name': persistTrack?.name,
        'track_language': persistTrack?.language,
        'track_source': persistTrack?.source,
        'is_off': isOff ? 1 : 0,
        'delay_seconds': existingDelay,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<double> getSubtitleDelay(
    String imdbId, {
    int? tmdbId,
    String mediaType = 'movie',
    int? season,
    int? episode,
  }) async {
    final pref = await getSavedSubtitlePreference(
      imdbId,
      tmdbId: tmdbId,
      mediaType: mediaType,
      season: season,
      episode: episode,
    );
    return pref.delaySeconds;
  }

  Future<void> setSubtitleDelay(
    String imdbId,
    double delay, {
    int? tmdbId,
    String mediaType = 'movie',
    int? season,
    int? episode,
  }) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return;
    final db = await _db;
    final mediaKey = LibraryDatabase.buildMediaKey(mediaType, imdbId, tmdbId);
    final prefKey = LibraryDatabase.buildSubtitlePrefKey(
      mediaType,
      imdbId,
      tmdbId,
      season: season,
      episode: episode,
    );
    final existing = await db.query(
      'subtitle_preferences',
      where: 'pref_key = ?',
      whereArgs: [prefKey],
      limit: 1,
    );
    final row = existing.isNotEmpty ? existing.first : null;
    await db.insert(
      'subtitle_preferences',
      {
        'pref_key': prefKey,
        'media_key': mediaKey,
        'season': mediaType == 'tv' ? season : null,
        'episode': mediaType == 'tv' ? episode : null,
        'track_url': row?['track_url'],
        'track_name': row?['track_name'],
        'track_language': row?['track_language'],
        'track_source': row?['track_source'],
        'is_off': row?['is_off'] ?? 0,
        'delay_seconds': delay,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- API BASE URL ---

  Future<String?> getApiBaseUrl() async {
    final prefs = await _instance;
    return prefs.getString(_apiBaseUrlKey);
  }

  Future<void> setApiBaseUrl(String url) async {
    final prefs = await _instance;
    await prefs.setString(_apiBaseUrlKey, url);
  }

  Future<void> resetApiBaseUrl() async {
    final prefs = await _instance;
    await prefs.remove(_apiBaseUrlKey);
  }

  // --- STREAM CACHE ---

  static const Duration defaultStreamCacheTtl = Duration(hours: 2);

  Future<CachedStreamsRecord?> getCachedStreams(
    String mediaType,
    String imdbId, {
    int? tmdbId,
    int? season,
    int? episode,
  }) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return null;
    final db = await _db;
    final cacheKey = LibraryDatabase.buildStreamCacheKey(
      mediaType,
      imdbId,
      tmdbId: tmdbId,
      season: season,
      episode: episode,
    );
    final rows = await db.query(
      'stream_cache',
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    final row = rows.first;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expiresMs = (row['expires_at'] as num?)?.toInt() ?? 0;
    if (expiresMs <= nowMs) {
      await db.delete('stream_cache', where: 'cache_key = ?', whereArgs: [cacheKey]);
      return null;
    }

    try {
      final rawList = json.decode(row['streams_json'] as String) as List? ?? const [];
      final streams = rawList
          .whereType<Map>()
          .map((m) => StreamSource.fromJson(Map<String, dynamic>.from(m)))
          .where((s) => s.url.isNotEmpty)
          .toList();
      if (streams.isEmpty) {
        await db.delete('stream_cache', where: 'cache_key = ?', whereArgs: [cacheKey]);
        return null;
      }
      return CachedStreamsRecord(
        streams: streams,
        currentBatch: (row['current_batch'] as num?)?.toInt() ?? 1,
        totalBatches: (row['total_batches'] as num?)?.toInt() ?? 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((row['created_at'] as num?)?.toInt() ?? nowMs),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresMs),
      );
    } catch (_) {
      await db.delete('stream_cache', where: 'cache_key = ?', whereArgs: [cacheKey]);
      return null;
    }
  }

  Future<void> saveCachedStreams(
    String mediaType,
    String imdbId,
    List<StreamSource> streams, {
    int? tmdbId,
    int? season,
    int? episode,
    int currentBatch = 1,
    int totalBatches = 1,
    Duration ttl = defaultStreamCacheTtl,
  }) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return;
    final cacheable = streams.where((s) => s.url.isNotEmpty && !s.isFailed).toList();
    if (cacheable.isEmpty) return;

    final db = await _db;
    final cacheKey = LibraryDatabase.buildStreamCacheKey(
      mediaType,
      imdbId,
      tmdbId: tmdbId,
      season: season,
      episode: episode,
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.insert(
      'stream_cache',
      {
        'cache_key': cacheKey,
        'streams_json': json.encode(cacheable.map((s) => s.toJson()).toList()),
        'current_batch': currentBatch,
        'total_batches': totalBatches < currentBatch ? currentBatch : totalBatches,
        'created_at': nowMs,
        'expires_at': nowMs + ttl.inMilliseconds,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearCachedStreamsForItem(
    String mediaType,
    String imdbId, {
    int? tmdbId,
    int? season,
    int? episode,
  }) async {
    if (imdbId.isEmpty && (tmdbId == null || tmdbId <= 0)) return;
    final db = await _db;
    final cacheKey = LibraryDatabase.buildStreamCacheKey(
      mediaType,
      imdbId,
      tmdbId: tmdbId,
      season: season,
      episode: episode,
    );
    await db.delete('stream_cache', where: 'cache_key = ?', whereArgs: [cacheKey]);
  }

  Future<void> clearAllStreamCache() async {
    final db = await _db;
    await db.delete('stream_cache');
  }

  Future<int> _directoryBytes(Directory dir, {Set<String> excludeDirs = const {}}) async {
    try {
      if (!await dir.exists()) return 0;
      int total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (entity is Directory) {
          if (excludeDirs.contains(name)) continue;
          total += await _directoryBytes(entity, excludeDirs: excludeDirs);
        } else if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<void> compactDatabase() async {
    try {
      final db = await _db;
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      await db.execute('VACUUM');
    } catch (_) {}
  }

  Future<void> clearAppTempCache() async {
    try {
      final dbDirPath = await getDatabasesPath();
      final cacheDir = Directory(p.join(Directory(dbDirPath).parent.path, 'cache'));
      if (!await cacheDir.exists()) return;
      await for (final entity in cacheDir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<AppStorageBreakdown> getStorageBreakdown() async {
    final db = await _db;
    final prefs = await _prefs;
    final dbDirPath = await getDatabasesPath();
    final dbDir = Directory(dbDirPath);
    final appRoot = dbDir.parent;

    final sizeFutures = await Future.wait([
      _directoryBytes(dbDir),
      _directoryBytes(Directory(p.join(appRoot.path, 'shared_prefs'))),
      _directoryBytes(Directory(p.join(appRoot.path, 'cache'))),
      _directoryBytes(Directory(p.join(appRoot.path, 'app_flutter')), excludeDirs: const {'flutter_assets'}),
      _directoryBytes(Directory(p.join(appRoot.path, 'files'))),
    ]);

    final databaseBytes = sizeFutures[0];
    final prefsBytes = sizeFutures[1];
    final tempCacheBytes = sizeFutures[2];
    final appFilesBytes = sizeFutures[3] + sizeFutures[4];

    int streamCacheBytes = 0;
    int cachedStreamTitles = 0;
    int historyCount = 0;
    try {
      final scRow = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COALESCE(SUM(LENGTH(CAST(streams_json AS BLOB)) + LENGTH(CAST(cache_key AS BLOB))), 0) FROM stream_cache'),
      );
      streamCacheBytes = (scRow ?? 0).clamp(0, databaseBytes);
      cachedStreamTitles = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM stream_cache')) ?? 0;
      historyCount = Sqflite.firstIntValue(
            await db.rawQuery("SELECT COUNT(*) FROM media_library WHERE library_state != 'none'"),
          ) ??
          0;
    } catch (_) {}

    int scraperScriptBytes = 0;
    int cachedScriptCount = 0;
    if (prefs != null) {
      for (final k in prefs.getKeys()) {
        if (k.startsWith('cache_script_') || k == 'cache_sources_json' || k == 'cache_router_js') {
          if (k.startsWith('cache_script_')) cachedScriptCount++;
          final val = prefs.getString(k);
          if (val != null) scraperScriptBytes += utf8.encode(val).length;
        }
      }
    }
    if (prefsBytes > 0 && scraperScriptBytes > prefsBytes) {
      scraperScriptBytes = prefsBytes;
    }

    final historyLibraryBytes = (databaseBytes - streamCacheBytes).clamp(0, databaseBytes);

    return AppStorageBreakdown(
      databaseBytes: databaseBytes,
      historyLibraryBytes: historyLibraryBytes,
      streamCacheBytes: streamCacheBytes,
      scraperScriptBytes: scraperScriptBytes,
      prefsBytes: prefsBytes,
      tempCacheBytes: tempCacheBytes,
      appFilesBytes: appFilesBytes,
      cachedStreamTitles: cachedStreamTitles,
      cachedScriptCount: cachedScriptCount,
      historyCount: historyCount,
    );
  }
}
