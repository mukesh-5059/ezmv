import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../models/continue_watching_entry.dart';
import '../models/movie_summary.dart';
import '../models/trakt_list_summary.dart';

class LibraryDatabase {
  static const String dbFileName = 'ezmv_library.db';
  static const int dbVersion = 3;
  static const String _migratedFlagKey = 'sqlite_library_migrated_v1';

  Database? _db;
  Future<Database>? _opening;

  static String buildMediaKey(String mediaType, String imdbId, int? tmdbId) {
    final normType = mediaType == 'tv' ? 'tv' : 'movie';
    if (imdbId.isNotEmpty) return '$normType:imdb:$imdbId';
    if (tmdbId != null && tmdbId > 0) return '$normType:tmdb:$tmdbId';
    return '$normType:unknown';
  }

  static String buildSubtitlePrefKey(
    String mediaType,
    String imdbId,
    int? tmdbId, {
    int? season,
    int? episode,
  }) {
    final mediaKey = buildMediaKey(mediaType, imdbId, tmdbId);
    if (mediaType == 'tv' && season != null && episode != null) {
      return '${mediaKey}_s${season}_e$episode';
    }
    return mediaKey;
  }

  static String buildStreamCacheKey(
    String mediaType,
    String imdbId, {
    int? tmdbId,
    int? season,
    int? episode,
  }) {
    return buildSubtitlePrefKey(mediaType, imdbId, tmdbId, season: season, episode: episode);
  }

  Future<void> _createStreamCacheTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stream_cache (
        cache_key TEXT PRIMARY KEY,
        streams_json TEXT NOT NULL,
        current_batch INTEGER NOT NULL DEFAULT 1,
        total_batches INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        expires_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _createSubtitlePreferencesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS subtitle_preferences (
        pref_key TEXT PRIMARY KEY,
        media_key TEXT NOT NULL,
        season INTEGER,
        episode INTEGER,
        track_url TEXT,
        track_name TEXT,
        track_language TEXT,
        track_source TEXT,
        is_off INTEGER NOT NULL DEFAULT 0,
        delay_seconds REAL NOT NULL DEFAULT 0.0,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  Future<Database> open({required SharedPreferences prefs}) async {
    if (_db != null && _db!.isOpen) return _db!;
    if (_opening != null) return _opening!;

    _opening = _initDb(prefs);
    try {
      _db = await _opening;
      return _db!;
    } finally {
      _opening = null;
    }
  }

  Future<Database> _initDb(SharedPreferences prefs) async {
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, dbFileName);
    final db = await openDatabase(
      dbPath,
      version: dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE media_items (
            media_key TEXT PRIMARY KEY,
            imdb_id TEXT NOT NULL DEFAULT '',
            tmdb_id INTEGER,
            media_type TEXT NOT NULL,
            title TEXT NOT NULL,
            poster_path TEXT,
            backdrop_path TEXT,
            overview TEXT,
            release_date TEXT,
            rating_score REAL,
            vote_count INTEGER,
            genres_json TEXT,
            original_language TEXT,
            series_status TEXT,
            is_ongoing INTEGER NOT NULL DEFAULT 0,
            seasons_json TEXT,
            released_episodes_json TEXT,
            library_state TEXT NOT NULL DEFAULT 'none',
            active_season INTEGER,
            active_episode INTEGER,
            active_position_ms INTEGER NOT NULL DEFAULT 0,
            active_duration_ms INTEGER NOT NULL DEFAULT 0,
            last_watched_season INTEGER,
            last_watched_episode INTEGER,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_media_imdb ON media_items(imdb_id)');
        await db.execute('CREATE INDEX idx_media_tmdb ON media_items(tmdb_id)');
        await db.execute('CREATE INDEX idx_media_state_updated ON media_items(library_state, updated_at DESC)');

        await db.execute('''
          CREATE TABLE episode_progress (
            media_key TEXT NOT NULL,
            season INTEGER NOT NULL,
            episode INTEGER NOT NULL,
            position_ms INTEGER NOT NULL DEFAULT 0,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            is_completed INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (media_key, season, episode)
          )
        ''');
        await db.execute('CREATE INDEX idx_ep_media_completed ON episode_progress(media_key, is_completed)');

        await db.execute('''
          CREATE TABLE watchlist (
            media_key TEXT PRIMARY KEY,
            imdb_id TEXT NOT NULL DEFAULT '',
            tmdb_id INTEGER,
            media_type TEXT NOT NULL,
            movie_json TEXT NOT NULL,
            added_at INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_watchlist_added ON watchlist(added_at DESC)');

        await db.execute('''
          CREATE TABLE starred_lists (
            id INTEGER PRIMARY KEY,
            list_json TEXT NOT NULL,
            added_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE favorite_actors (
            tmdb_id INTEGER PRIMARY KEY,
            added_at INTEGER NOT NULL
          )
        ''');

        await _createSubtitlePreferencesTable(db);
        await _createStreamCacheTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createSubtitlePreferencesTable(db);
        if (oldVersion < 3) await _createStreamCacheTable(db);
      },
    );

    if (prefs.getBool(_migratedFlagKey) != true) {
      await _migrateFromPrefs(db, prefs);
      await prefs.setBool(_migratedFlagKey, true);
    }

    return db;
  }

  Future<void> _migrateFromPrefs(Database db, SharedPreferences prefs) async {
    await db.transaction((txn) async {
      final completedSeriesIds = (prefs.getStringList('completed_series_ids') ?? []).toSet();

      final completedRaw = prefs.getString('completed_watching_entries');
      if (completedRaw != null && completedRaw.isNotEmpty) {
        try {
          final list = (json.decode(completedRaw) as List? ?? [])
              .whereType<Map<String, dynamic>>()
              .map(ContinueWatchingEntry.fromJson);
          for (final entry in list) {
            final key = buildMediaKey(entry.mediaType, entry.imdbId, entry.tmdbId);
            final isSeriesDone = entry.isTv && entry.imdbId.isNotEmpty && completedSeriesIds.contains(entry.imdbId);
            final state = !entry.isTv
                ? 'completed'
                : (isSeriesDone ? 'completed' : 'caught_up');
            await txn.insert(
              'media_items',
              {
                'media_key': key,
                'imdb_id': entry.imdbId,
                'tmdb_id': entry.tmdbId,
                'media_type': entry.mediaType,
                'title': entry.title,
                'poster_path': entry.posterPath,
                'backdrop_path': entry.backdropPath,
                'overview': entry.overview,
                'release_date': entry.releaseDate,
                'rating_score': entry.ratingScore,
                'vote_count': entry.voteCount,
                'genres_json': entry.genres != null ? json.encode(entry.genres) : null,
                'original_language': entry.originalLanguage,
                'library_state': state,
                'active_position_ms': entry.isTv ? 0 : entry.positionMs,
                'active_duration_ms': entry.isTv ? 0 : entry.durationMs,
                'last_watched_season': entry.season,
                'last_watched_episode': entry.episode,
                'updated_at': entry.updatedAt.millisecondsSinceEpoch,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            if (entry.isTv && entry.season != null && entry.episode != null) {
              await txn.insert(
                'episode_progress',
                {
                  'media_key': key,
                  'season': entry.season!,
                  'episode': entry.episode!,
                  'position_ms': entry.positionMs,
                  'duration_ms': entry.durationMs,
                  'is_completed': 1,
                  'updated_at': entry.updatedAt.millisecondsSinceEpoch,
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }
        } catch (_) {}
      }

      final cwRaw = prefs.getString('continue_watching_entries');
      if (cwRaw != null && cwRaw.isNotEmpty) {
        try {
          final list = (json.decode(cwRaw) as List? ?? [])
              .whereType<Map<String, dynamic>>()
              .map(ContinueWatchingEntry.fromJson);
          for (final entry in list) {
            final key = buildMediaKey(entry.mediaType, entry.imdbId, entry.tmdbId);
            final state = entry.isCompleted ? 'completed' : 'watching';
            await txn.insert(
              'media_items',
              {
                'media_key': key,
                'imdb_id': entry.imdbId,
                'tmdb_id': entry.tmdbId,
                'media_type': entry.mediaType,
                'title': entry.title,
                'poster_path': entry.posterPath,
                'backdrop_path': entry.backdropPath,
                'overview': entry.overview,
                'release_date': entry.releaseDate,
                'rating_score': entry.ratingScore,
                'vote_count': entry.voteCount,
                'genres_json': entry.genres != null ? json.encode(entry.genres) : null,
                'original_language': entry.originalLanguage,
                'library_state': state,
                'active_season': entry.season,
                'active_episode': entry.episode,
                'active_position_ms': entry.positionMs,
                'active_duration_ms': entry.durationMs,
                'last_watched_season': entry.season,
                'last_watched_episode': entry.episode,
                'updated_at': entry.updatedAt.millisecondsSinceEpoch,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            if (entry.isTv && entry.season != null && entry.episode != null) {
              await txn.insert(
                'episode_progress',
                {
                  'media_key': key,
                  'season': entry.season!,
                  'episode': entry.episode!,
                  'position_ms': entry.positionMs,
                  'duration_ms': entry.durationMs,
                  'is_completed': entry.isCompleted ? 1 : 0,
                  'updated_at': entry.updatedAt.millisecondsSinceEpoch,
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }
        } catch (_) {}
      }

      final watchlistRaw = prefs.getString('user_watchlist');
      if (watchlistRaw != null && watchlistRaw.isNotEmpty) {
        try {
          final items = (json.decode(watchlistRaw) as List? ?? [])
              .whereType<Map<String, dynamic>>()
              .map(MovieSummary.fromJson)
              .toList();
          var ts = DateTime.now().millisecondsSinceEpoch;
          for (final movie in items) {
            final key = buildMediaKey(movie.mediaType, movie.imdbId, movie.tmdbId);
            await txn.insert(
              'watchlist',
              {
                'media_key': key,
                'imdb_id': movie.imdbId,
                'tmdb_id': movie.tmdbId,
                'media_type': movie.mediaType,
                'movie_json': json.encode(movie.toJson()),
                'added_at': ts--,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        } catch (_) {}
      }

      final starredRaw = prefs.getString('starred_trakt_lists');
      if (starredRaw != null && starredRaw.isNotEmpty) {
        try {
          final items = (json.decode(starredRaw) as List? ?? [])
              .whereType<Map<String, dynamic>>()
              .map(TraktListSummary.fromJson)
              .toList();
          var ts = DateTime.now().millisecondsSinceEpoch;
          for (final item in items) {
            await txn.insert(
              'starred_lists',
              {
                'id': item.id,
                'list_json': json.encode(item.toJson()),
                'added_at': ts--,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        } catch (_) {}
      }

      final actorIds = prefs.getStringList('favorite_actor_ids') ?? [];
      var ts = DateTime.now().millisecondsSinceEpoch;
      for (final rawId in actorIds) {
        final id = int.tryParse(rawId);
        if (id == null) continue;
        await txn.insert(
          'favorite_actors',
          {'tmdb_id': id, 'added_at': ts--},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
  }
}
