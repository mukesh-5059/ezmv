import { Bindings, AdditionalMovieDetails, MovieSummary, Genre, RequestTrace, TvEpisodeSummary, TvSeasonResponse } from '../types/api';
import { CompositeRating, MdblistItem } from '../types/upstream';
import { MdblistService } from './mdblist';
import { ConfigService } from './config';
import { AnimeService, isAnimeSeries } from './anime';
import { resolveGenres } from '../config/genres';
import { CacheService } from './cache';

const RATING_TTL_SECONDS = 86400 * 2;
const TOMBSTONE_TTL_SECONDS = 86400;
const TMDB_META_TTL_SECONDS = 43200;

export const MOVIE_SUMMARY_COLS = 'imdb_id, tmdb_id, media_type, title, year, release_date, poster_path, backdrop_path, overview, runtime, genres, original_language, rating_score, votes, metadata_updated_at, ratings_updated_at';
export const MOVIE_SUMMARY_COLS_M = 'm.imdb_id, m.tmdb_id, m.media_type, m.title, m.year, m.release_date, m.poster_path, m.backdrop_path, m.overview, m.runtime, m.genres, m.original_language, m.rating_score, m.votes, m.metadata_updated_at, m.ratings_updated_at';

interface CachedTmdbTvMeta {
  cast: any[];
  status: string | null;
  is_ongoing: boolean;
  genres: Array<{ id?: number; name?: string }>;
  original_language: string | null;
  origin_country: string[];
  seasons: Array<{ season_number: number; name?: string; episode_count?: number }>;
}

function isRatingStale(ratingsUpdatedAt?: number | null): boolean {
  if (!ratingsUpdatedAt) return true;
  return ratingsUpdatedAt < Math.floor(Date.now() / 1000) - RATING_TTL_SECONDS;
}

export class CatalogService {
  private db: D1Database;
  private mdblist: MdblistService;
  private tmdbApiKey: string;
  private config: ConfigService;
  private anime: AnimeService;
  private cache = new CacheService();

  constructor(env: Bindings) {
    this.db = env.DB;
    this.mdblist = new MdblistService(env.MDBLIST_API_KEY);
    this.tmdbApiKey = env.TMDB_API_KEY || '';
    this.config = new ConfigService(env.CONFIG_KV);
    this.anime = new AnimeService(this.tmdbApiKey);
  }

  private async getTmdbTvMeta(tmdbId: number): Promise<CachedTmdbTvMeta | null> {
    if (!this.tmdbApiKey || !tmdbId) return null;
    const cacheKey = `https://cache.internal/v1/tmdb-tv-meta/${tmdbId}`;
    const cached = await this.cache.get<CachedTmdbTvMeta>(cacheKey);
    if (cached) return cached;

    try {
      const url = `https://api.themoviedb.org/3/tv/${tmdbId}?api_key=${this.tmdbApiKey}&append_to_response=credits`;
      const resp = await fetch(url, {
        headers: { Accept: 'application/json', 'User-Agent': 'CloudflareWorker/1.0' },
        signal: AbortSignal.timeout(6000),
      });
      if (!resp.ok) return null;
      const tmdbData: any = await resp.json();
      const meta: CachedTmdbTvMeta = {
        cast: Array.isArray(tmdbData.credits?.cast)
          ? tmdbData.credits.cast.slice(0, 20).map((c: any) => ({
              tmdb_id: c.id,
              name: c.name || '',
              character: c.character || '',
              profile_path: c.profile_path ? `https://image.tmdb.org/t/p/w185${c.profile_path}` : null,
              order: c.order,
            }))
          : [],
        status: tmdbData.status || null,
        is_ongoing: tmdbData.status === 'Returning Series' || Boolean(tmdbData.in_production),
        genres: Array.isArray(tmdbData.genres) ? tmdbData.genres : [],
        original_language: tmdbData.original_language || null,
        origin_country: Array.isArray(tmdbData.origin_country) ? tmdbData.origin_country : [],
        seasons: Array.isArray(tmdbData.seasons)
          ? tmdbData.seasons.map((s: any) => ({
              season_number: s.season_number,
              name: s.name,
              episode_count: s.episode_count,
            }))
          : [],
      };
      await this.cache.set(cacheKey, meta, TMDB_META_TTL_SECONDS);
      return meta;
    } catch (err: any) {
      console.warn(`[TMDb tv meta error for ${tmdbId}]:`, err?.message || err);
      return null;
    }
  }

  private async getD1TvContext(tmdbId: number): Promise<{ imdbId: string | null; genres: string[]; originalLanguage: string | null }> {
    if (!this.db || !tmdbId) return { imdbId: null, genres: [], originalLanguage: null };
    try {
      const row = await this.db
        .prepare('SELECT imdb_id, genres, original_language FROM movies WHERE tmdb_id = ? LIMIT 1')
        .bind(`tv:${tmdbId}`)
        .first<{ imdb_id?: string; genres?: string; original_language?: string }>();
      if (!row) return { imdbId: null, genres: [], originalLanguage: null };
      const parsedGenres = row.genres ? (JSON.parse(row.genres) as string[]) : [];
      return {
        imdbId: row.imdb_id || null,
        genres: Array.isArray(parsedGenres) ? parsedGenres : [],
        originalLanguage: row.original_language || null,
      };
    } catch {
      return { imdbId: null, genres: [], originalLanguage: null };
    }
  }

  // Resolve multiple movie IDs: checks D1 first, batches missing to MDBList, upserts D1, returns in requested order
  async resolveMovies(imdbIds: string[], trace?: RequestTrace, mediaType: 'all' | 'movie' | 'tv' = 'all'): Promise<MovieSummary[]> {
    if (!imdbIds.length) return [];

    // 1. Check D1 for known items
    const lookup = new Map<string, MovieSummary>();
    const tombstonedIds = new Set<string>();
    const missingIds: string[] = [];

    const cleanIds = imdbIds.filter(Boolean);
    const now = Math.floor(Date.now() / 1000);

    const tD1 = Date.now();
    if (this.db && cleanIds.length > 0) {
      const placeholders = cleanIds.map(() => '?').join(',');
      const query = `SELECT ${MOVIE_SUMMARY_COLS} FROM v_movies WHERE imdb_id IN (${placeholders})`;

      const { results } = await this.db.prepare(query).bind(...cleanIds).all<any>();

      for (const row of results || []) {
        if (row.title === '[UNAVAILABLE]') {
          if (now - (row.metadata_updated_at || 0) < TOMBSTONE_TTL_SECONDS) tombstonedIds.add(row.imdb_id);
          continue;
        }
        if (isRatingStale(row.ratings_updated_at)) continue;

        const summary = rowToMovieSummary(row);
        if (summary.imdb_id) lookup.set(summary.imdb_id, summary);
      }
    }
    const d1ReadDuration = Date.now() - tD1;
    if (trace) trace.add(`d1_read: HIT ${lookup.size}/${cleanIds.length} (tombstones: ${tombstonedIds.size}) in ${d1ReadDuration}ms`);

    for (const id of cleanIds) if (!lookup.has(id) && !tombstonedIds.has(id)) missingIds.push(id);

    // 2. Batch fetch missing items from MDBList
    if (missingIds.length > 0) {
      const tMdb = Date.now();
      const [fetchedItems, rules] = await Promise.all([
        this.mdblist.batchMovies(missingIds, mediaType),
        this.config.getRatingRules(),
      ]);
      if (trace) trace.add(`mdblist: FETCH ${Date.now() - tMdb}ms (${fetchedItems.length} items)`);

      const fetchedIdSet = new Set<string>();
      for (const item of fetchedItems) {
        const id = item.ids?.imdb || item.imdbid;
        if (id) fetchedIdSet.add(id);
      }
      const unindexedIds = missingIds.filter((id) => !fetchedIdSet.has(id));

      const tUpsert = Date.now();
      const [freshSummaries] = await Promise.all([
        fetchedItems.length > 0 ? this.upsertBatch(fetchedItems, rules) : Promise.resolve([] as MovieSummary[]),
        unindexedIds.length > 0 && this.db ? this.tombstoneImdbIds(unindexedIds) : Promise.resolve(),
      ]);
      if (trace && this.db && fetchedItems.length > 0) trace.add(`d1_upsert: ${Date.now() - tUpsert}ms`);

      for (const summary of freshSummaries) {
        if (summary.imdb_id) lookup.set(summary.imdb_id, summary);
      }
    }

    // 3. Assemble results matching requested ordering
    const finalResults: MovieSummary[] = [];
    for (const id of imdbIds) {
      const item = lookup.get(id);
      if (item) finalResults.push(item);
    }

    return finalResults;
  }

  private async tombstoneImdbIds(ids: string[]): Promise<void> {
    if (!this.db || !ids.length) return;
    const now = Math.floor(Date.now() / 1000);
    const statements = ids.map((id) =>
      this.db
        .prepare(
          `INSERT INTO movies (imdb_id, title, updated_at) VALUES (?, '[UNAVAILABLE]', ?)
           ON CONFLICT(imdb_id) DO UPDATE SET title = '[UNAVAILABLE]', updated_at = excluded.updated_at`
        )
        .bind(id, now)
    );
    await this.db.batch(statements).catch((err) => console.warn('[Tombstone error]:', err?.message));
  }

  async resolveByTmdbItems(
    items: Array<{ id: number; media_type: 'movie' | 'tv' }>,
    trace?: RequestTrace
  ): Promise<MovieSummary[]> {
    if (!items.length) return [];

    const lookup = new Map<string, MovieSummary>();
    const compositeKeys = Array.from(new Set(items.map((i) => `${i.media_type}:${i.id}`)));

    const tD1 = Date.now();
    if (this.db && compositeKeys.length > 0) {
      const chunks: string[][] = [];
      for (let i = 0; i < compositeKeys.length; i += 100) chunks.push(compositeKeys.slice(i, i + 100));
      const chunkResults = await Promise.all(
        chunks.map((chunk) => {
          const placeholders = chunk.map(() => '?').join(',');
          const query = `SELECT ${MOVIE_SUMMARY_COLS} FROM v_movies WHERE tmdb_id IN (${placeholders})`;
          return this.db.prepare(query).bind(...chunk).all<any>();
        }),
      );
      for (const { results } of chunkResults) {
        for (const row of results || []) {
          if (row.title === '[UNAVAILABLE]' || isRatingStale(row.ratings_updated_at)) continue;
          const summary = rowToMovieSummary(row);
          if (summary.imdb_id && row.tmdb_id) lookup.set(row.tmdb_id, summary);
        }
      }
    }

    if (trace) trace.add(`d1_read_tmdb: HIT ${lookup.size}/${items.length} in ${Date.now() - tD1}ms`);

    const missingItems: Array<{ id: number; media_type: 'movie' | 'tv' }> = [];
    for (const it of items) {
      const key = `${it.media_type}:${it.id}`;
      if (!lookup.has(key)) missingItems.push(it);
    }

    if (missingItems.length > 0) {
      const tMdb = Date.now();
      const [fetchedItems, rules] = await Promise.all([
        this.mdblist.batchByTmdbIds(missingItems),
        this.config.getRatingRules(),
      ]);
      if (trace) trace.add(`mdblist_tmdb: FETCH ${Date.now() - tMdb}ms (${fetchedItems.length} items)`);

      if (fetchedItems.length > 0) {
        const tUpsert = Date.now();
        const freshSummaries = await this.upsertBatch(fetchedItems, rules);
        if (trace && this.db) trace.add(`d1_upsert: ${Date.now() - tUpsert}ms`);

        for (const summary of freshSummaries) {
          if (summary.imdb_id && summary.tmdb_id) {
            lookup.set(`${summary.media_type}:${summary.tmdb_id}`, summary);
          }
        }
      }
    }

    return Array.from(lookup.values()).filter((item) => item.imdb_id?.startsWith('tt'));
  }

  async getSingleMovie(
    tmdb_id: number,
    media_type: string,
    trace?: { add: (s: string) => void },
  ): Promise<AdditionalMovieDetails | null> {
    if (!tmdb_id || !this.tmdbApiKey) return null;
    const details: AdditionalMovieDetails = {};

    if (media_type === 'tv') {
      const tmdbPromise = this.getTmdbTvMeta(tmdb_id);
      const d1Ctx = await this.getD1TvContext(tmdb_id);
      const d1IsAnime = isAnimeSeries({
        genres: d1Ctx.genres,
        originalLanguage: d1Ctx.originalLanguage,
      });

      const animePromise = d1IsAnime
        ? this.anime.getAnimeSeasons(
            tmdb_id,
            d1Ctx.imdbId,
            trace,
            undefined,
            () => tmdbPromise.then((m) => m?.seasons),
          )
        : Promise.resolve(null);

      const [tmdbMeta, earlyAnimeSeasons] = await Promise.all([tmdbPromise, animePromise]);
      if (!tmdbMeta) return null;

      details.cast = tmdbMeta.cast;
      details.status = tmdbMeta.status;
      details.is_ongoing = tmdbMeta.is_ongoing;

      if (earlyAnimeSeasons && earlyAnimeSeasons.length > 0) {
        details.seasons = earlyAnimeSeasons;
      } else if (!d1IsAnime) {
        const combinedIsAnime = isAnimeSeries({
          genres: [...d1Ctx.genres, ...tmdbMeta.genres],
          originalLanguage: d1Ctx.originalLanguage || tmdbMeta.original_language,
          originCountries: tmdbMeta.origin_country,
        });
        if (combinedIsAnime) {
          const animeSeasons = await this.anime.getAnimeSeasons(tmdb_id, d1Ctx.imdbId, trace, tmdbMeta.seasons);
          if (animeSeasons && animeSeasons.length > 0) details.seasons = animeSeasons;
        }
      }

      if (!details.seasons || details.seasons.length === 0) {
        details.seasons = tmdbMeta.seasons
          .filter((s) => s.season_number > 0)
          .map((s) => ({
            season_number: s.season_number,
            name: s.name || `Season ${s.season_number}`,
            episode_count: s.episode_count || 0,
          }));
      }
      return details;
    }

    try {
      const url = `https://api.themoviedb.org/3/movie/${tmdb_id}?api_key=${this.tmdbApiKey}&append_to_response=credits`;
      const resp = await fetch(url, {
        headers: { Accept: 'application/json', 'User-Agent': 'CloudflareWorker/1.0' },
        signal: AbortSignal.timeout(6000),
      });
      if (!resp.ok) return null;
      const tmdbData: any = await resp.json();
      if (Array.isArray(tmdbData.credits?.cast)) {
        details.cast = tmdbData.credits.cast.slice(0, 20).map((c: any) => ({
          tmdb_id: c.id,
          name: c.name || '',
          character: c.character || '',
          profile_path: c.profile_path ? `https://image.tmdb.org/t/p/w185${c.profile_path}` : null,
          order: c.order,
        }));
      }
      return details;
    } catch (err: any) {
      console.warn(`[TMDb credits error for ${media_type}:${tmdb_id}]:`, err.message);
      return null;
    }
  }

  async getTvSeason(
    tmdbId: number,
    seasonNumber: number,
    trace?: { add: (s: string) => void },
  ): Promise<TvSeasonResponse | null> {
    if (!tmdbId) return null;

    const d1Ctx = await this.getD1TvContext(tmdbId);
    let isAnime = isAnimeSeries({
      genres: d1Ctx.genres,
      originalLanguage: d1Ctx.originalLanguage,
    });

    let tmdbSeasons: Array<{ season_number: number; name?: string; episode_count?: number }> | undefined;
    if (!isAnime && this.tmdbApiKey && d1Ctx.genres.length === 0) {
      const meta = await this.getTmdbTvMeta(tmdbId);
      if (meta) {
        tmdbSeasons = meta.seasons;
        isAnime = isAnimeSeries({
          genres: meta.genres,
          originalLanguage: meta.original_language,
          originCountries: meta.origin_country,
        });
      }
    }

    if (isAnime && seasonNumber > 0) {
      const animeSeason = await this.anime.getAnimeSeason(tmdbId, seasonNumber, d1Ctx.imdbId, trace, tmdbSeasons);
      if (animeSeason && animeSeason.episodes.length > 0) {
        return animeSeason;
      }
    }

    if (!this.tmdbApiKey) return null;

    const url = `https://api.themoviedb.org/3/tv/${tmdbId}/season/${seasonNumber}?api_key=${this.tmdbApiKey}`;
    try {
      const resp = await fetch(url, {
        headers: { Accept: 'application/json', 'User-Agent': 'CloudflareWorker/1.0' },
        signal: AbortSignal.timeout(8000),
      });

      if (!resp.ok) return null;

      const data: any = await resp.json();
      const now = Date.now();

      const episodes: TvEpisodeSummary[] = Array.isArray(data.episodes)
        ? data.episodes.map((ep: any) => {
            const airDate = ep.air_date || null;
            const isReleased = Boolean(airDate && new Date(airDate).getTime() <= now);
            return {
              episode_number: ep.episode_number,
              name: ep.name || `Episode ${ep.episode_number}`,
              overview: ep.overview || '',
              still_path: ep.still_path ? `https://image.tmdb.org/t/p/w500${ep.still_path}` : null,
              air_date: airDate,
              runtime: ep.runtime ?? null,
              is_released: isReleased,
            };
          })
        : [];

      return {
        season_number: data.season_number ?? seasonNumber,
        name: data.name || `Season ${seasonNumber}`,
        episode_count: episodes.length,
        episodes,
      };
    } catch (err: any) {
      console.warn(`[TMDb season error for TMDb:${tmdbId} S${seasonNumber}]:`, err.message);
      return null;
    }
  }


  // Bulk upsert into movies and ratings tables
  private async upsertBatch(items: MdblistItem[], preloadedRules?: any): Promise<MovieSummary[]> {
    if (!items.length) return [];
    const now = Math.floor(Date.now() / 1000);
    const statements: D1PreparedStatement[] = [];
    const summaries: MovieSummary[] = [];
    const rules = preloadedRules ?? (await this.config.getRatingRules());

    for (const item of items) {
      const comp = MdblistService.computeRating(item, rules);
      const summary = this.mdblistItemToSummary(item, comp);
      if (!summary.imdb_id) continue;
      if (!summary.poster_path && (!item.ratings || item.ratings.length === 0)) continue;
      summaries.push(summary);

      if (!this.db) continue;

      const year = summary.release_date ? Number(summary.release_date.slice(0, 4)) : null;
      const genresJson = JSON.stringify(summary.genres.map((g) => g.slug));

      // Metadata upsert
      statements.push(
        this.db.prepare(`
          INSERT INTO movies (imdb_id, tmdb_id, media_type, title, year, release_date, poster_path, backdrop_path, overview, runtime, genres, original_language, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(imdb_id) DO UPDATE SET
            tmdb_id = COALESCE(excluded.tmdb_id, movies.tmdb_id),
            media_type = excluded.media_type,
            title = excluded.title,
            year = COALESCE(excluded.year, movies.year),
            release_date = COALESCE(NULLIF(excluded.release_date, ''), movies.release_date),
            poster_path = COALESCE(NULLIF(excluded.poster_path, ''), movies.poster_path),
            backdrop_path = COALESCE(NULLIF(excluded.backdrop_path, ''), movies.backdrop_path),
            overview = COALESCE(NULLIF(excluded.overview, ''), movies.overview),
            runtime = COALESCE(excluded.runtime, movies.runtime),
            genres = CASE WHEN excluded.genres != '[]' AND excluded.genres != '' THEN excluded.genres ELSE movies.genres END,
            original_language = COALESCE(NULLIF(excluded.original_language, ''), movies.original_language),
            updated_at = excluded.updated_at
        `).bind(
          summary.imdb_id,
          summary.tmdb_id ? `${summary.media_type}:${summary.tmdb_id}` : null,
          summary.media_type,
          summary.title || 'Unknown',
          year,
          summary.release_date,
          summary.poster_path,
          summary.backdrop_path,
          summary.overview,
          item.runtime || null,
          genresJson,
          item.language || null,
          now
        ),
        this.db.prepare(`
          INSERT INTO ratings (imdb_id, ratings, rating_score, votes, updated_at)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(imdb_id) DO UPDATE SET
            ratings = excluded.ratings,
            rating_score = excluded.rating_score,
            votes = excluded.votes,
            updated_at = excluded.updated_at
        `).bind(summary.imdb_id, comp.ratingsJson, summary.rating_score, summary.vote_count, now)
      );
    }

    if (this.db && statements.length > 0) {
      const batches: Promise<unknown>[] = [];
      for (let i = 0; i < statements.length; i += 50) {
        batches.push(this.db.batch(statements.slice(i, i + 50)));
      }
      await Promise.all(batches);
    }

    return summaries;
  }

  private mdblistItemToSummary(item: MdblistItem, comp: CompositeRating): MovieSummary {
    const rawGenres = item.genres || [];
    const seen = new Set<string>();
    const genres: Genre[] = [];
    for (const g of rawGenres) {
      const rawStr = typeof g === 'string' ? g : String(g?.name || g?.title || g?.slug || '');
      if (!rawStr.trim()) continue;
      for (const resolved of resolveGenres(rawStr)) {
        if (!seen.has(resolved.slug)) {
          seen.add(resolved.slug);
          genres.push(resolved);
        }
      }
    }
    const year = item.year || (item.released ? Number(item.released.slice(0, 4)) : 0);

    return {
      imdb_id: item.ids?.imdb || item.imdbid || '',
      tmdb_id: item.ids?.tmdb || item.tmdbid || null,
      title: item.title || '',
      overview: item.description || '',
      release_date: item.released || (year ? `${year}-01-01` : ''),
      poster_path: item.poster || '',
      backdrop_path: item.backdrop || '',
      rating_score: comp.rating_score,
      vote_count: comp.votes,
      media_type: item.type === 'show' ? 'tv' : 'movie',
      genres,
      original_language: item.language || '',
      runtime: item.runtime ?? 0
    };
  }
}

// Map D1 row to MovieSummary
export function rowToMovieSummary(row: any): MovieSummary {
  const slugs: string[] = row.genres ? JSON.parse(row.genres) : [];
  const genres: Genre[] = slugs.flatMap(resolveGenres);
  const tmdb_id = row.tmdb_id ? Number(row.tmdb_id.split(':')[1]) : null;

  return {
    imdb_id: row.imdb_id,
    tmdb_id,
    title: row.title || '',
    overview: row.overview || '',
    release_date: row.release_date || '',
    poster_path: row.poster_path || '',
    backdrop_path: row.backdrop_path || '',
    rating_score: row.rating_score ?? 0,
    vote_count: row.votes,
    media_type: row.media_type,
    genres,
    original_language: row.original_language || '',
    runtime: row.runtime ?? 0
  };
}
