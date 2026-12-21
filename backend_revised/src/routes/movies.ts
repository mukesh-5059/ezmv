import { Hono } from 'hono';
import { Bindings, AdditionalMovieDetails, TvSeasonResponse, Variables } from '../types';
import { CatalogService } from '../services/catalog';
import { CacheService, deferCacheWrite } from '../services/cache';
import { isProfane } from '../services/profanity';

export const moviesRouter = new Hono<{ Bindings: Bindings; Variables: Variables }>();

// POST /api/v1/movies/resolve
moviesRouter.post('/resolve', async (c) => {
  const body = await c.req.json().catch(() => ({}));
  const imdbIds: string[] = Array.isArray(body?.imdb_ids) ? body.imdb_ids : [];
  if (!imdbIds.length) return c.json({ items: [] });

  const mediaType = body?.media_type === 'movie' || body?.media_type === 'tv' ? body.media_type : 'all';
  const minRating = typeof body?.min_rating === 'number' ? body.min_rating : undefined;

  const catalog = new CatalogService(c.env);
  const trace = c.get('trace');
  let movies = await catalog.resolveMovies(imdbIds.slice(0, 100), trace, mediaType);
  movies = movies.filter((m) => !isProfane(m.title) && !isProfane(m.overview));
  if (mediaType !== 'all')
    movies = movies.filter((m) => m.media_type === mediaType);
  if (minRating !== undefined && minRating > 0)
    movies = movies.filter((m) => m.rating_score >= minRating);

  return c.json({ items: movies });
});

// GET /api/v1/movies/tv/:tmdb_id/season/:season_number
moviesRouter.get('/tv/:tmdb_id/season/:season_number', async (c) => {
  const tmdbId = Number(c.req.param('tmdb_id'));
  const seasonNumber = Number(c.req.param('season_number'));

  if (isNaN(tmdbId) || tmdbId <= 0) return c.json({ error: 'Invalid tmdb_id parameter (must be numeric TMDb ID).' }, 400);
  if (isNaN(seasonNumber) || seasonNumber < 0) return c.json({ error: 'Invalid season_number parameter.' }, 400);

  const cacheKey = `https://cache.internal/v3/movies/tv/${tmdbId}/season/${seasonNumber}`;
  const cacheService = new CacheService();

  const trace = c.get('trace');
  const isRefresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';
  const tCache = Date.now();
  const cached = isRefresh ? null : await cacheService.get<TvSeasonResponse>(cacheKey);
  if (trace) trace.add(`cache: ${cached ? 'HIT' : 'MISS'} ${Date.now() - tCache}ms`);

  if (cached) {
    c.header('Cache-Control', 'public, max-age=86400, stale-while-revalidate=43200');
    return c.json(cached);
  }

  const tTmdb = Date.now();
  const catalog = new CatalogService(c.env);
  const seasonDetails = await catalog.getTvSeason(tmdbId, seasonNumber, trace);
  if (trace) {
    trace.add(`TMDB: ${Date.now() - tTmdb}ms`);
    c.header('X-Worker-Trace', trace.steps.join(' -> '));
  }

  if (!seasonDetails) return c.json({ error: `Season ${seasonNumber} not found for TMDb ID ${tmdbId}` }, 404);

  deferCacheWrite(c, cacheService.set(cacheKey, seasonDetails, 86400));
  c.header('Cache-Control', 'public, max-age=86400, stale-while-revalidate=43200');

  return c.json(seasonDetails);
});

// GET /api/v1/movies/:media_type/:tmdb_id
moviesRouter.get('/:media_type/:tmdb_id', async (c) => {
  const mediaTypeParam = c.req.param('media_type').toLowerCase();
  const tmdbId = Number(c.req.param('tmdb_id'));

  if (mediaTypeParam !== 'movie' && mediaTypeParam !== 'tv')
    return c.json({ error: 'Invalid media_type. Must be "movie" or "tv".' }, 400);

  if (isNaN(tmdbId) || tmdbId <= 0) return c.json({ error: 'Invalid tmdb_id parameter (must be numeric TMDb ID).' }, 400); 

  const cacheKey = `https://cache.internal/v3/movies/${mediaTypeParam}/${tmdbId}`;
  const cacheService = new CacheService();

  const trace = c.get('trace');
  const isRefresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';
  const tCache = Date.now();
  const cached = isRefresh ? null : await cacheService.get<AdditionalMovieDetails>(cacheKey);
  if (trace) trace.add(`cache: ${cached ? 'HIT' : 'MISS'} ${Date.now() - tCache}ms`);

  if (cached) {
    c.header('Cache-Control', 'public, max-age=86400, stale-while-revalidate=43200');
    return c.json(cached);
  }
  const tTmdb = Date.now();
  const catalog = new CatalogService(c.env);
  const movieDetails = await catalog.getSingleMovie(tmdbId, mediaTypeParam, trace);
  if (trace) {
    trace.add(`TMDB: ${Date.now() - tTmdb}ms`);
    c.header('X-Worker-Trace', trace.steps.join(' -> '));
  }

  if (!movieDetails) return c.json({ error: 'Movie not found' }, 404);

  deferCacheWrite(c, cacheService.set(cacheKey, movieDetails, 86400));
  c.header('Cache-Control', 'public, max-age=86400, stale-while-revalidate=43200');

  return c.json(movieDetails);
});
