import { Hono } from 'hono';
import { Bindings, PaginatedMoviesResponse, SearchFilters, Variables } from '../types';
import { TmdbSearchService } from '../services/tmdbsearch';
import { CacheService, deferCacheWrite } from '../services/cache';
import { MOVIE_SUMMARY_COLS, rowToMovieSummary } from '../services/catalog';

export const searchRouter = new Hono<{ Bindings: Bindings; Variables: Variables }>();

// GET /api/v1/search (TMDb fallback search, default 20 items per page)
searchRouter.get('/', async (c) => {
  const query = c.req.query('query')?.trim() || c.req.query('q')?.trim() || '';

  const page = Math.max(1, Number(c.req.query('page') || 1));
  const PAGE_SIZE = 20;

  const typeParam = (c.req.query('type') || c.req.query('media_type'))?.trim().toLowerCase();
  const media_type: SearchFilters['media_type'] = (typeParam === 'movie' || typeParam === 'tv') ? typeParam : 'all';
  const genre = c.req.query('genre')?.trim().toLowerCase();
  const yearQuery = c.req.query('year')?.trim();
  const year = yearQuery && !isNaN(Number(yearQuery)) ? Number(yearQuery) : undefined;
  const minRatingQuery = c.req.query('min_rating')?.trim();
  const min_rating = minRatingQuery && !isNaN(Number(minRatingQuery)) ? Number(minRatingQuery) : undefined;

  const filters: SearchFilters = { media_type, genre, year, min_rating };

  const filterKeyPart = `&t=${media_type}&g=${genre || ''}&y=${year || ''}&min_r=${min_rating || ''}`;
  const cacheKey = `https://cache.internal/v2/search?q=${encodeURIComponent(query.toLowerCase())}&page=${page}${filterKeyPart}`;
  const cacheService = new CacheService();

  const trace = c.get('trace');
  const isRefresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';
  const tCache = Date.now();
  const cached = isRefresh ? null : await cacheService.get<any>(cacheKey);
  if (trace) trace.add(`cache: ${cached ? 'HIT' : 'MISS'} ${Date.now() - tCache}ms`);

  if (cached) {
    return c.json(cached, 200, {
      'Cache-Control': 'public, max-age=43200, stale-while-revalidate=86400',
    });
  }

  // When query is empty, serve popular catalog movies from D1
  if (!query) {
    const conditions: string[] = ["title != '[UNAVAILABLE]'"];
    const params: any[] = [];

    if (filters.media_type && filters.media_type !== 'all') {
      conditions.push('media_type = ?');
      params.push(filters.media_type);
    }
    if (filters.genre) {
      conditions.push('LOWER(genres) LIKE ?');
      params.push(`%"${filters.genre.toLowerCase()}"%`);
    }
    if (filters.year !== undefined) {
      if (filters.year === 2020) conditions.push('year >= 2020 AND year <= 2029');
      else if (filters.year === 2010) conditions.push('year >= 2010 AND year <= 2019');
      else if (filters.year === 2000) conditions.push('year >= 2000 AND year <= 2009');
      else if (filters.year === 1990) conditions.push('year >= 1990 AND year <= 1999');
      else if (filters.year === 1980) conditions.push('year < 1990');
      else {
        conditions.push('year = ?');
        params.push(filters.year);
      }
    }
    if (filters.min_rating !== undefined && filters.min_rating > 0) {
      conditions.push('rating_score >= ?');
      params.push(filters.min_rating);
    }

    const offset = (page - 1) * PAGE_SIZE;
    const tD1 = Date.now();
    const whereClause = conditions.join(' AND ');

    const [countRow, rows] = await Promise.all([
      c.env.DB
        .prepare(`SELECT COUNT(*) as total FROM v_movies WHERE ${whereClause}`)
        .bind(...params)
        .first<{ total: number }>(),
      c.env.DB
        .prepare(`SELECT ${MOVIE_SUMMARY_COLS} FROM v_movies WHERE ${whereClause} ORDER BY votes DESC, rating_score DESC LIMIT ? OFFSET ?`)
        .bind(...params, PAGE_SIZE, offset)
        .all<any>(),
    ]);

    const totalItems = countRow?.total || 0;
    const totalPages = Math.ceil(totalItems / PAGE_SIZE) || 1;

    if (trace) trace.add(`d1: POPULAR_CATALOG (${rows.results?.length || 0} items) in ${Date.now() - tD1}ms`);

    const items = (rows.results || []).map((row) => rowToMovieSummary(row));
    const hasMore = page < totalPages;

    const result: PaginatedMoviesResponse = {
      items,
      page,
      total_pages: totalPages,
      total_items: totalItems,
      has_more: hasMore,
      next_page: hasMore ? page + 1 : null,
    };

    if (items.length > 0) {
      deferCacheWrite(c, cacheService.set(cacheKey, result, 43200));
      return c.json(result, 200, {
        'Cache-Control': 'public, max-age=43200, stale-while-revalidate=86400',
      });
    }

    return c.json(result, 200, {
      'Cache-Control': 'no-cache, no-store, must-revalidate',
    });
  }

  const tmdbSearch = new TmdbSearchService(c.env);
  const result = await tmdbSearch.search(query, page, filters, trace);

  if (result.items.length > 0) {
    deferCacheWrite(c, cacheService.set(cacheKey, result, 43200));
    return c.json(result, 200, {
      'Cache-Control': 'public, max-age=43200, stale-while-revalidate=86400',
    });
  }

  return c.json(result, 200, {
    'Cache-Control': 'no-cache, no-store, must-revalidate',
  });
});
