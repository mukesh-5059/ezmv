import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/actor_profile.dart';
import '../models/dashboard.dart';
import '../models/dashboard_lane.dart';
import '../models/genre.dart';
import '../models/movie_details.dart';
import '../models/movie_summary.dart';
import '../models/paginated_response.dart';
import '../models/stream_progress_event.dart';
import '../models/stream_source.dart';
import '../models/subtitle_track.dart';
import '../models/trakt_list_summary.dart';
import '../models/tv_season.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException(status: $statusCode, message: $message)';
}

class _CacheEntry<T> {
  final T data;
  final DateTime expiresAt;
  _CacheEntry(this.data, Duration ttl) : expiresAt = DateTime.now().add(ttl);
  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class ApiClient {
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://backend-revised.mkdummy2025.workers.dev',
  );
  static const String defaultTraktClientId = String.fromEnvironment(
    'TRAKT_CLIENT_ID',
    defaultValue: 'zUuItEK6mSCt9rDcABSVvfOAboEx4kI5ZMvVW8KxVa0',
  );
  static const String traktBaseUrl = 'https://api.trakt.tv';

  static ApiClient instance = ApiClient();

  final String baseUrl;
  final String traktClientId;
  final bool enableClientTrakt;
  final http.Client _client;
  http.Client get httpClient => _client;

  static const Duration cacheTtl = Duration(hours: 24);
  final Map<String, _CacheEntry<PaginatedResponse<MovieSummary>>> _searchCache = {};
  final Map<String, _CacheEntry<MovieSummary>> _movieCache = {};
  final Map<String, _CacheEntry<dynamic>> _responseCache = {};
  final Map<String, Future<dynamic>> _inFlight = {};

  void clearCache() {
    _searchCache.clear();
    _movieCache.clear();
    _responseCache.clear();
    _inFlight.clear();
  }

  Future<T> _cachedGet<T>(
    String key,
    Duration ttl,
    Future<T> Function() loader, {
    bool refresh = false,
  }) {
    if (!refresh) {
      final hit = _responseCache[key];
      if (hit != null && !hit.isExpired) return Future<T>.value(hit.data as T);
      final pending = _inFlight[key];
      if (pending != null) return pending.then((v) => v as T);
    }
    final req = loader().then((data) {
      _responseCache[key] = _CacheEntry<dynamic>(data, ttl);
      _inFlight.remove(key);
      return data;
    }).catchError((Object e, StackTrace st) {
      _inFlight.remove(key);
      Error.throwWithStackTrace(e, st);
    });
    _inFlight[key] = req;
    return req;
  }

  ApiClient({
    String baseUrl = defaultBaseUrl,
    String traktClientId = defaultTraktClientId,
    bool? enableClientTrakt,
    http.Client? client,
  })  : baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
        traktClientId = traktClientId,
        enableClientTrakt = enableClientTrakt ?? true,
        _client = client ?? http.Client();

  Map<String, String> get _traktHeaders => {
    'Content-Type': 'application/json',
    'trakt-api-version': '2',
    'trakt-api-key': traktClientId,
    'User-Agent': 'MoviesStreamingApp/1.0',
  };

  Uri _buildUri(String path, [Map<String, String>? queryParams]) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final fullUrl = '$baseUrl$cleanPath';
    final uri = Uri.parse(fullUrl);
    if (queryParams == null || queryParams.isEmpty) return uri;
    return uri.replace(queryParameters: queryParams);
  }

  Future<dynamic> _get(String path, [Map<String, String>? queryParams]) async {
    final uri = _buildUri(path, queryParams);
    final response = await _client.get(
      uri,
      headers: {'Accept': 'application/json'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return json.decode(utf8.decode(response.bodyBytes));
    }
    throw ApiException(response.statusCode, response.body);
  }

  Future<dynamic> _post(String path, Map<String, dynamic> body) async {
    final uri = _buildUri(path);
    final response = await _client.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: json.encode(body),
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return json.decode(utf8.decode(response.bodyBytes));
    }
    throw ApiException(response.statusCode, response.body);
  }

  Future<List<MovieSummary>> resolveMovies(
    List<String> imdbIds, {
    String? mediaType,
    double? minRating,
  }) async {
    if (imdbIds.isEmpty) return [];

    final resolved = <String, MovieSummary>{};
    final missingIds = <String>[];

    for (final id in imdbIds) {
      final cached = _movieCache[id];
      if (cached != null && !cached.isExpired) {
        resolved[id] = cached.data;
      } else {
        missingIds.add(id);
      }
    }

    if (missingIds.isNotEmpty) {
      final body = <String, dynamic>{'imdb_ids': missingIds};
      if (mediaType != null && mediaType.isNotEmpty && mediaType != 'all') body['media_type'] = mediaType;
      if (minRating != null && minRating > 0) body['min_rating'] = minRating;

      final data = await _post('/api/v1/movies/resolve', body);
      final items = (data['items'] as List? ?? []);
      for (final raw in items) {
        final movie = MovieSummary.fromJson(raw as Map<String, dynamic>);
        if (movie.imdbId.isNotEmpty) {
          resolved[movie.imdbId] = movie;
          if (_movieCache.length >= 500) _movieCache.remove(_movieCache.keys.first);
          _movieCache[movie.imdbId] = _CacheEntry(movie, cacheTtl);
        }
      }
    }

    final result = <MovieSummary>[];
    for (final id in imdbIds) {
      final m = resolved[id];
      if (m != null) {
        if (mediaType != null && mediaType.isNotEmpty && mediaType != 'all' && m.mediaType != mediaType) continue;
        if (minRating != null && minRating > 0 && m.ratingScore < minRating) continue;
        result.add(m);
      }
    }
    return result;
  }

  Future<List<Genre>> getGenres() {
    return _cachedGet('genres', const Duration(minutes: 10), () async {
      final data = await _get('/api/v1/genres');
      final list = data as List? ?? [];
      return list.map((item) => Genre.fromJson(item as Map<String, dynamic>)).toList();
    });
  }

  Future<List<DashboardMeta>> getDashboards() {
    return _cachedGet('dashboards', const Duration(minutes: 5), () async {
      final data = await _get('/api/v1/dashboard');
      final list = data as List? ?? [];
      return list.map((item) => DashboardMeta.fromJson(item as Map<String, dynamic>)).toList();
    });
  }

  Future<Dashboard> getDashboard(String dashboardId, {bool refresh = false}) {
    return _cachedGet(
      'dashboard:$dashboardId',
      const Duration(minutes: 2),
      () async {
        final queryParams = <String, String>{};
        if (refresh) queryParams['refresh'] = 'true';
        final data = await _get('/api/v1/dashboard/$dashboardId', queryParams);
        return Dashboard.fromJson(data as Map<String, dynamic>);
      },
      refresh: refresh,
    );
  }

  Future<DashboardLane> getLane(
    String dashboardId,
    String laneId, {
    int page = 1,
    String? type,
    String? genre,
    int? year,
    double? minRating,
    String? sortBy,
    bool refresh = false,
  }) async {
    final queryParams = <String, String>{'page': '$page'};
    if (type != null && type.isNotEmpty && type != 'all') queryParams['type'] = type;
    if (genre != null && genre.isNotEmpty) queryParams['genre'] = genre;
    if (year != null) queryParams['year'] = '$year';
    if (minRating != null) queryParams['min_rating'] = '$minRating';
    if (sortBy != null && sortBy.isNotEmpty) queryParams['sort_by'] = sortBy;
    if (refresh) queryParams['refresh'] = 'true';

    final data = await _get('/api/v1/dashboard/$dashboardId/lanes/$laneId', queryParams);
    return DashboardLane.fromJson(data as Map<String, dynamic>);
  }

  Future<MovieDetails> getMovieDetails(
    String mediaType,
    dynamic id, {
    MovieSummary? initialMovie,
    bool refresh = false,
  }) {
    return _cachedGet(
      'details:$mediaType:$id',
      const Duration(minutes: 3),
      () async {
        final queryParams = refresh ? <String, String>{'refresh': 'true'} : null;
        dynamic targetId = id;
        MovieSummary? resolvedSummary = initialMovie;
        if (targetId is String && targetId.startsWith('tt')) {
          final resolvedList = await resolveMovies([targetId], mediaType: mediaType);
          if (resolvedList.isNotEmpty) {
            resolvedSummary = resolvedList.first;
            if (resolvedSummary.tmdbId != null && resolvedSummary.tmdbId! > 0) {
              targetId = resolvedSummary.tmdbId;
            }
          }
        }
        final data = await _get('/api/v1/movies/$mediaType/$targetId', queryParams);
        return MovieDetails.fromAdditional(
          data as Map<String, dynamic>,
          summary: resolvedSummary,
        );
      },
      refresh: refresh,
    );
  }

  Future<TvSeason> getTvSeason(int tmdbId, int seasonNumber) {
    return _cachedGet('season:$tmdbId:$seasonNumber', const Duration(minutes: 3), () async {
      final data = await _get('/api/v1/movies/tv/$tmdbId/season/$seasonNumber');
      return TvSeason.fromJson(data as Map<String, dynamic>);
    });
  }

  Future<List<StreamSource>> getStreams(
    String mediaType,
    String imdbId, {
    int? season,
    int? episode,
    int? tvdbSeason,
    int? tvdbEpisode,
    String? originalLanguage,
    String? defaultLanguage,
    bool refresh = false,
  }) async {
    final queryParams = <String, String>{};
    if (season != null) queryParams['season'] = '$season';
    if (episode != null) queryParams['episode'] = '$episode';
    if (tvdbSeason != null && tvdbSeason > 0) queryParams['tvdb_season'] = '$tvdbSeason';
    if (tvdbEpisode != null && tvdbEpisode > 0) queryParams['tvdb_episode'] = '$tvdbEpisode';
    if (originalLanguage != null && originalLanguage.isNotEmpty) {
      queryParams['original_language'] = originalLanguage;
    }
    if (defaultLanguage != null && defaultLanguage.isNotEmpty) {
      queryParams['default_language'] = defaultLanguage;
    }
    if (refresh) queryParams['refresh'] = 'true';

    final data = await _get('/api/v1/streams/$mediaType/$imdbId', queryParams);
    final map = data as Map<String, dynamic>;
    final rawStreams = map['streams'] as List? ?? [];
    return rawStreams.map((s) => StreamSource.fromJson(s as Map<String, dynamic>)).toList();
  }

  Stream<StreamProgressEvent> getStreamsProgressive(
    String mediaType,
    String imdbId, {
    int? season,
    int? episode,
    int? tvdbSeason,
    int? tvdbEpisode,
    String? originalLanguage,
    String? defaultLanguage,
    bool refresh = false,
  }) async* {
    final queryParams = <String, String>{'sse': 'true'};
    if (season != null) queryParams['season'] = '$season';
    if (episode != null) queryParams['episode'] = '$episode';
    if (tvdbSeason != null && tvdbSeason > 0) queryParams['tvdb_season'] = '$tvdbSeason';
    if (tvdbEpisode != null && tvdbEpisode > 0) queryParams['tvdb_episode'] = '$tvdbEpisode';
    if (originalLanguage != null && originalLanguage.isNotEmpty) {
      queryParams['original_language'] = originalLanguage;
    }
    if (defaultLanguage != null && defaultLanguage.isNotEmpty) {
      queryParams['default_language'] = defaultLanguage;
    }
    if (refresh) queryParams['refresh'] = 'true';

    final uri = _buildUri('/api/v1/streams/$mediaType/$imdbId', queryParams);
    final request = http.Request('GET', uri);
    request.headers['Accept'] = 'text/event-stream';

    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      yield StreamProgressEvent.error('HTTP ${response.statusCode}: $body');
      return;
    }

    final contentType = response.headers['content-type'] ?? '';
    if (!contentType.contains('text/event-stream')) {
      final body = await response.stream.bytesToString();
      try {
        final parsed = json.decode(body) as Map<String, dynamic>;
        final rawStreams = parsed['streams'] as List? ?? [];
        final streams = rawStreams
            .map((s) => StreamSource.fromJson(s as Map<String, dynamic>))
            .toList();
        yield StreamProgressEvent.done(streams);
      } catch (e) {
        yield StreamProgressEvent.error('Failed to parse streams: $e');
      }
      return;
    }

    String currentEvent = 'message';
    final dataBuffer = StringBuffer();

    await for (final line in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      final trimmed = line.trimRight();
      if (trimmed.isEmpty) {
        if (dataBuffer.isNotEmpty) {
          final dataStr = dataBuffer.toString().trim();
          dataBuffer.clear();

          try {
            final parsed = json.decode(dataStr) as Map<String, dynamic>;
            if (currentEvent == 'progress') {
              yield StreamProgressEvent.progress(
                provider: parsed['provider'] as String? ?? 'unknown',
                status: StreamProgressStatus.fromString(parsed['status'] as String? ?? ''),
                count: (parsed['count'] as num?)?.toInt(),
              );
            } else if (currentEvent == 'done') {
              final rawStreams = parsed['streams'] as List? ?? [];
              final streams = rawStreams
                  .map((s) => StreamSource.fromJson(s as Map<String, dynamic>))
                  .toList();
              yield StreamProgressEvent.done(streams);
            } else if (currentEvent == 'error') {
              yield StreamProgressEvent.error(parsed['error'] as String? ?? 'Unknown error');
            }
          } catch (_) {
            // Ignore parse errors on individual SSE chunks
          }
        }
        currentEvent = 'message';
      } else if (trimmed.startsWith('event:')) {
        currentEvent = trimmed.substring(6).trim();
      } else if (trimmed.startsWith('data:')) {
        final dataPart = trimmed.substring(5).trimLeft();
        if (dataBuffer.isNotEmpty) dataBuffer.write('\n');
        dataBuffer.write(dataPart);
      }
    }

    // Flush any trailing event
    if (dataBuffer.isNotEmpty) {
      final dataStr = dataBuffer.toString().trim();
      try {
        final parsed = json.decode(dataStr) as Map<String, dynamic>;
        if (currentEvent == 'progress') {
          yield StreamProgressEvent.progress(
            provider: parsed['provider'] as String? ?? 'unknown',
            status: StreamProgressStatus.fromString(parsed['status'] as String? ?? ''),
            count: (parsed['count'] as num?)?.toInt(),
          );
        } else if (currentEvent == 'done') {
          final rawStreams = parsed['streams'] as List? ?? [];
          final streams = rawStreams
              .map((s) => StreamSource.fromJson(s as Map<String, dynamic>))
              .toList();
          yield StreamProgressEvent.done(streams);
        } else if (currentEvent == 'error') {
          yield StreamProgressEvent.error(parsed['error'] as String? ?? 'Unknown error');
        }
      } catch (_) {}
    }
  }

  Future<List<SubtitleTrack>> getSubtitles(
    String mediaType,
    String imdbId, {
    int? season,
    int? episode,
    String? language,
  }) async {
    final queryParams = <String, String>{};
    if (season != null) queryParams['season'] = '$season';
    if (episode != null) queryParams['episode'] = '$episode';
    if (language != null && language.isNotEmpty) queryParams['language'] = language;

    final data = await _get('/api/v1/subtitles/$mediaType/$imdbId', queryParams);
    final list = data as List? ?? [];
    return list
        .whereType<Map>()
        .map((s) {
          final map = Map<String, dynamic>.from(s);
          map.putIfAbsent('source', () => 'OpenSubtitles');
          return SubtitleTrack.fromJson(map);
        })
        .toList();
  }

  Future<List<ActorSummary>> getActors() {
    return _cachedGet('actors', const Duration(minutes: 5), () async {
      final data = await _get('/api/v1/actors');
      final list = data as List? ?? [];
      return list.map((item) => ActorSummary.fromJson(item as Map<String, dynamic>)).toList();
    });
  }

  Future<ActorProfile> getActorProfile(int tmdbId) {
    return _cachedGet('actor:$tmdbId', const Duration(minutes: 5), () async {
      final data = await _get('/api/v1/actors/$tmdbId');
      return ActorProfile.fromJson(data as Map<String, dynamic>);
    });
  }

  Future<PaginatedResponse<MovieSummary>> search(
    String query, {
    int page = 1,
    String? type,
    String? genre,
    int? year,
    double? minRating,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return PaginatedResponse<MovieSummary>(
        items: [],
        page: page,
        totalPages: 0,
        totalItems: 0,
        hasMore: false,
        nextPage: null,
      );
    }

    final searchKey = '$cleanQuery:$page:${type ?? ""}:${genre ?? ""}:${year ?? ""}:${minRating ?? ""}';
    final cached = _searchCache[searchKey];
    if (cached != null && !cached.isExpired) return cached.data;

    final response = await _executeSearch(cleanQuery, page: page, type: type, genre: genre, year: year, minRating: minRating);
    if (_searchCache.length >= 50) _searchCache.remove(_searchCache.keys.first);
    _searchCache[searchKey] = _CacheEntry(response, cacheTtl);
    return response;
  }

  Future<PaginatedResponse<MovieSummary>> _executeSearch(
    String cleanQuery, {
    int page = 1,
    String? type,
    String? genre,
    int? year,
    double? minRating,
  }) async {
    if (enableClientTrakt && traktClientId.isNotEmpty) {
      try {
        String endpointType = 'movie,show';
        if (type == 'movie') endpointType = 'movie';
        else if (type == 'tv') endpointType = 'show';

        final queryParams = <String, String>{
          'query': cleanQuery,
          'page': '$page',
          'limit': '100',
        };
        if (genre != null && genre.isNotEmpty) queryParams['genres'] = genre;
        if (year != null) queryParams['years'] = '$year';

        final traktUri = Uri.parse('$traktBaseUrl/search/$endpointType').replace(queryParameters: queryParams);
        final resp = await _client.get(
          traktUri,
          headers: _traktHeaders,
        ).timeout(const Duration(seconds: 10));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final pageHeader = int.tryParse(resp.headers['x-pagination-page'] ?? '') ?? page;
          final totalPages = int.tryParse(resp.headers['x-pagination-page-count'] ?? '') ?? 0;
          final totalItems = int.tryParse(resp.headers['x-pagination-item-count'] ?? '') ?? 0;

          final rawList = json.decode(utf8.decode(resp.bodyBytes)) as List? ?? [];
          final imdbIds = <String>[];
          for (final item in rawList) {
            final payload = item['movie'] ?? item['show'];
            final imdbId = payload?['ids']?['imdb'] as String?;
            if (imdbId != null && imdbId.startsWith('tt')) imdbIds.add(imdbId);
          }

          if (imdbIds.isNotEmpty) {
            var movies = await resolveMovies(imdbIds, mediaType: type, minRating: minRating);
            if (type != null && type.isNotEmpty && type != 'all') {
              movies = movies.where((m) => m.mediaType == type).toList();
            }
            if (genre != null && genre.isNotEmpty) {
              final targetGenre = genre.toLowerCase();
              movies = movies.where((m) => m.genres.any((g) => g.slug.toLowerCase() == targetGenre)).toList();
            }
            if (minRating != null && minRating > 0) {
              movies = movies.where((m) => m.ratingScore >= minRating).toList();
            }
            if (year != null) {
              movies = movies.where((m) {
                final y = int.tryParse(m.year);
                if (y == null) return false;
                if (year == 2020) return y >= 2020 && y <= 2029;
                if (year == 2010) return y >= 2010 && y <= 2019;
                if (year == 2000) return y >= 2000 && y <= 2009;
                if (year == 1990) return y >= 1990 && y <= 1999;
                if (year == 1980) return y < 1990;
                return y == year;
              }).toList();
            }

            if (movies.isNotEmpty || page > 1) {
              final hasMore = pageHeader < totalPages;
              return PaginatedResponse<MovieSummary>(
                items: movies,
                page: pageHeader,
                totalPages: totalPages,
                totalItems: totalItems,
                hasMore: hasMore,
                nextPage: hasMore ? pageHeader + 1 : null,
              );
            }
          }
        }
      } catch (_) {}
    }

    return _searchBackend(cleanQuery, page: page, type: type, genre: genre, year: year, minRating: minRating);
  }

  Future<PaginatedResponse<MovieSummary>> _searchBackend(
    String query, {
    int page = 1,
    String? type,
    String? genre,
    int? year,
    double? minRating,
  }) async {
    final queryParams = <String, String>{
      'q': query,
      'page': '$page',
    };
    if (type != null && type.isNotEmpty && type != 'all') queryParams['type'] = type;
    if (genre != null && genre.isNotEmpty) queryParams['genre'] = genre;
    if (year != null) queryParams['year'] = '$year';
    if (minRating != null) queryParams['min_rating'] = '$minRating';

    final data = await _get('/api/v1/search', queryParams);
    return PaginatedResponse<MovieSummary>.fromJson(
      data as Map<String, dynamic>,
      (item) => MovieSummary.fromJson(item as Map<String, dynamic>),
    );
  }

  Future<PaginatedResponse<TraktListSummary>> getPopularLists({int page = 1}) async {
    if (enableClientTrakt && traktClientId.isNotEmpty) {
      try {
        final uri = Uri.parse('$traktBaseUrl/lists/popular?page=$page&limit=100');
        final resp = await _client.get(
          uri,
          headers: _traktHeaders,
        ).timeout(const Duration(seconds: 10));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final pageHeader = int.tryParse(resp.headers['x-pagination-page'] ?? '') ?? page;
          final totalPages = int.tryParse(resp.headers['x-pagination-page-count'] ?? '') ?? 0;
          final totalItems = int.tryParse(resp.headers['x-pagination-item-count'] ?? '') ?? 0;

          final rawList = json.decode(utf8.decode(resp.bodyBytes)) as List? ?? [];
          final items = <TraktListSummary>[];
          for (final item in rawList) {
            if (item is! Map<String, dynamic>) continue;
            final summary = TraktListSummary.fromJson(item);
            if (summary.id > 0 && summary.name.isNotEmpty) items.add(summary);
          }

          return PaginatedResponse<TraktListSummary>(
            items: items,
            page: pageHeader,
            totalPages: totalPages,
            totalItems: totalItems,
            hasMore: pageHeader < totalPages,
            nextPage: pageHeader < totalPages ? pageHeader + 1 : null,
          );
        }
      } catch (_) {}
    }

    return PaginatedResponse<TraktListSummary>(
      items: [],
      page: page,
      totalPages: 0,
      totalItems: 0,
      hasMore: false,
      nextPage: null,
    );
  }

  Future<PaginatedResponse<TraktListSummary>> searchLists(String query, {int page = 1}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return PaginatedResponse<TraktListSummary>(
        items: [],
        page: page,
        totalPages: 0,
        totalItems: 0,
        hasMore: false,
        nextPage: null,
      );
    }

    if (enableClientTrakt && traktClientId.isNotEmpty) {
      try {
        final uri = Uri.parse('$traktBaseUrl/search/list?query=${Uri.encodeComponent(cleanQuery)}&page=$page&limit=100');
        final resp = await _client.get(
          uri,
          headers: _traktHeaders,
        ).timeout(const Duration(seconds: 10));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final pageHeader = int.tryParse(resp.headers['x-pagination-page'] ?? '') ?? page;
          final totalPages = int.tryParse(resp.headers['x-pagination-page-count'] ?? '') ?? 0;
          final totalItems = int.tryParse(resp.headers['x-pagination-item-count'] ?? '') ?? 0;

          final rawList = json.decode(utf8.decode(resp.bodyBytes)) as List? ?? [];
          final items = <TraktListSummary>[];
          for (final item in rawList) {
            if (item is! Map<String, dynamic>) continue;
            final summary = TraktListSummary.fromJson(item);
            if (summary.id > 0 && summary.name.isNotEmpty) items.add(summary);
          }

          return PaginatedResponse<TraktListSummary>(
            items: items,
            page: pageHeader,
            totalPages: totalPages,
            totalItems: totalItems,
            hasMore: pageHeader < totalPages,
            nextPage: pageHeader < totalPages ? pageHeader + 1 : null,
          );
        }
      } catch (_) {}
    }

    return PaginatedResponse<TraktListSummary>(
      items: [],
      page: page,
      totalPages: 0,
      totalItems: 0,
      hasMore: false,
      nextPage: null,
    );
  }

  Future<PaginatedResponse<MovieSummary>> getListItems(
    int listId, {
    int page = 1,
    String? type,
    String? genre,
    int? year,
    double? minRating,
    String? sortBy,
    String? sortOrder,
  }) async {
    if (enableClientTrakt && traktClientId.isNotEmpty) {
      try {
        String subpath = '/items/movie,show,season,episode';
        if (type == 'movie') {
          subpath = '/items/movies';
        } else if (type == 'tv') {
          subpath = '/items/show,season,episode';
        }

        final queryParams = <String, String>{
          'page': '$page',
          'limit': '100',
        };
        if (sortBy != null && sortBy.isNotEmpty) {
          queryParams['sort_by'] = sortBy;
        }
        if (sortOrder != null && sortOrder.isNotEmpty) {
          queryParams['sort_how'] = sortOrder;
        }

        final queryString = queryParams.entries
            .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
            .join('&');
        final uri = Uri.parse('$traktBaseUrl/lists/$listId$subpath?$queryString');

        final resp = await _client.get(
          uri,
          headers: _traktHeaders,
        ).timeout(const Duration(seconds: 10));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final pageHeader = int.tryParse(resp.headers['x-pagination-page'] ?? '') ?? page;
          final totalPages = int.tryParse(resp.headers['x-pagination-page-count'] ?? '') ?? 0;
          final totalItems = int.tryParse(resp.headers['x-pagination-item-count'] ?? '') ?? 0;

          final rawList = json.decode(utf8.decode(resp.bodyBytes)) as List? ?? [];
          final parsedEntries = <({
            String imdbId,
            int? entryId,
            String traktType,
            int? seasonNumber,
            int? episodeNumber,
            String? episodeTitle,
          })>[];
          final uniqueImdbIds = <String>[];
          final seenImdb = <String>{};

          for (final item in rawList) {
            if (item is! Map<String, dynamic>) continue;
            final itemType = item['type'] as String?;
            if (itemType == 'person' || (item['person'] != null && item['movie'] == null && item['show'] == null)) {
              continue;
            }

            final episodeMap = item['episode'] as Map<String, dynamic>?;
            final seasonMap = item['season'] as Map<String, dynamic>?;
            final showMap = item['show'] as Map<String, dynamic>?;
            final movieMap = item['movie'] as Map<String, dynamic>?;

            String? traktType;
            String? imdbId;
            int? seasonNumber;
            int? episodeNumber;
            String? episodeTitle;

            if (itemType == 'episode' || episodeMap != null) {
              traktType = 'episode';
              imdbId = showMap?['ids']?['imdb'] as String?;
              seasonNumber = (episodeMap?['season'] as num?)?.toInt();
              episodeNumber = (episodeMap?['number'] as num?)?.toInt();
              episodeTitle = episodeMap?['title'] as String?;
            } else if (itemType == 'season' || seasonMap != null) {
              traktType = 'season';
              imdbId = showMap?['ids']?['imdb'] as String?;
              seasonNumber = (seasonMap?['number'] as num?)?.toInt();
            } else if (itemType == 'show' || showMap != null) {
              traktType = 'show';
              imdbId = showMap?['ids']?['imdb'] as String?;
            } else if (itemType == 'movie' || movieMap != null) {
              traktType = 'movie';
              imdbId = movieMap?['ids']?['imdb'] as String?;
            }

            if (traktType == null || imdbId == null || !imdbId.startsWith('tt')) continue;
            parsedEntries.add((
              imdbId: imdbId,
              entryId: (item['id'] as num?)?.toInt(),
              traktType: traktType,
              seasonNumber: seasonNumber,
              episodeNumber: episodeNumber,
              episodeTitle: episodeTitle,
            ));
            if (seenImdb.add(imdbId)) uniqueImdbIds.add(imdbId);
          }

          if (uniqueImdbIds.isEmpty) {
            return PaginatedResponse<MovieSummary>(
              items: [],
              page: pageHeader,
              totalPages: totalPages,
              totalItems: totalItems,
              hasMore: pageHeader < totalPages,
              nextPage: pageHeader < totalPages ? pageHeader + 1 : null,
            );
          }

          final resolved = await resolveMovies(uniqueImdbIds, mediaType: type, minRating: minRating);
          final byImdb = <String, MovieSummary>{
            for (final m in resolved)
              if (m.imdbId.isNotEmpty) m.imdbId: m,
          };
          var movies = <MovieSummary>[];
          for (final entry in parsedEntries) {
            final base = byImdb[entry.imdbId];
            if (base == null) continue;
            movies.add(base.copyWith(
              listEntryId: entry.entryId,
              traktType: entry.traktType,
              seasonNumber: entry.seasonNumber,
              episodeNumber: entry.episodeNumber,
              episodeTitle: entry.episodeTitle,
            ));
          }
          if (type != null && type.isNotEmpty && type != 'all') {
            movies = movies.where((m) => m.mediaType == type).toList();
          }
          if (genre != null && genre.isNotEmpty) {
            final targetGenre = genre.toLowerCase();
            movies = movies.where((m) => m.genres.any((g) => g.slug.toLowerCase() == targetGenre)).toList();
          }
          if (minRating != null && minRating > 0) {
            movies = movies.where((m) => m.ratingScore >= minRating).toList();
          }
          if (year != null) {
            movies = movies.where((m) {
              final y = int.tryParse(m.year);
              if (y == null) return false;
              if (year == 2020) return y >= 2020 && y <= 2029;
              if (year == 2010) return y >= 2010 && y <= 2019;
              if (year == 2000) return y >= 2000 && y <= 2009;
              if (year == 1990) return y >= 1990 && y <= 1999;
              if (year == 1980) return y < 1990;
              return y == year;
            }).toList();
          }

          final hasMore = pageHeader < totalPages;
          return PaginatedResponse<MovieSummary>(
            items: movies,
            page: pageHeader,
            totalPages: totalPages,
            totalItems: totalItems,
            hasMore: hasMore,
            nextPage: hasMore ? pageHeader + 1 : null,
          );
        }
      } catch (_) {}
    }

    return PaginatedResponse<MovieSummary>(
      items: [],
      page: page,
      totalPages: 0,
      totalItems: 0,
      hasMore: false,
      nextPage: null,
    );
  }

  Future<List<MovieSummary>> _fetchTraktMovieList(Uri uri) async {
    if (enableClientTrakt && traktClientId.isNotEmpty) {
      try {
        final resp = await _client.get(
          uri,
          headers: _traktHeaders,
        ).timeout(const Duration(seconds: 10));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final rawList = json.decode(utf8.decode(resp.bodyBytes)) as List? ?? [];
          final imdbIds = <String>[];
          for (final item in rawList) {
            if (item is! Map<String, dynamic>) continue;
            final payload = item['movie'] ?? item['show'];
            if (payload is! Map<String, dynamic>) continue;
            final imdbId = payload['ids']?['imdb'] as String?;
            if (imdbId != null && imdbId.startsWith('tt')) {
              imdbIds.add(imdbId);
            }
          }

          if (imdbIds.isNotEmpty) {
            return await resolveMovies(imdbIds, mediaType: 'movie');
          }
          return [];
        }
      } catch (_) {}
    }

    return [];
  }

  Future<List<MovieSummary>> getTrendingMovies({int page = 1, int limit = 20}) async {
    final uri = Uri.parse('$traktBaseUrl/movies/trending?page=$page&limit=$limit');
    return _fetchTraktMovieList(uri);
  }

  Future<List<MovieSummary>> getBoxOfficeMovies() async {
    final uri = Uri.parse('$traktBaseUrl/movies/boxoffice');
    return _fetchTraktMovieList(uri);
  }

  Future<List<MovieSummary>> getAnticipatedMovies({int page = 1, int limit = 20}) async {
    final uri = Uri.parse('$traktBaseUrl/movies/anticipated?page=$page&limit=$limit');
    return _fetchTraktMovieList(uri);
  }

  Future<List<MovieSummary>> getMostWatchedMovies({String period = 'weekly', int page = 1, int limit = 20}) async {
    final uri = Uri.parse('$traktBaseUrl/movies/watched/$period?page=$page&limit=$limit');
    return _fetchTraktMovieList(uri);
  }

  void close() => _client.close();
}
