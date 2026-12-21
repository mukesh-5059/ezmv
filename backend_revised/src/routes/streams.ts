import { Hono } from 'hono';
import { streamSSE } from 'hono/streaming';
import { Bindings, StreamsResponse, Variables } from '../types';
import { StreamsService } from '../services/streams';
import { CacheService, deferCacheWrite } from '../services/cache';

export const streamsRouter = new Hono<{ Bindings: Bindings; Variables: Variables }>();

// GET /api/v1/streams/:media_type/:imdb_id
streamsRouter.get('/:media_type/:imdb_id', async (c) => {
  const mediaTypeParam = c.req.param('media_type').toLowerCase();
  if (mediaTypeParam !== 'movie' && mediaTypeParam !== 'tv') {
    return c.json({ error: 'Invalid media_type parameter. Must be "movie" or "tv".' }, 400);
  }
  const mediaType: 'movie' | 'tv' = mediaTypeParam;

  const imdbId = c.req.param('imdb_id').trim();
  if (!imdbId.startsWith('tt')) {
    return c.json({ error: 'Invalid imdb_id parameter (must start with "tt").' }, 400);
  }

  const query = c.req.query();
  const season = query.season ? Number(query.season) : undefined;
  const episode = query.episode ? Number(query.episode) : undefined;
  const rawTvdbS = query.tvdb_season ? Number(query.tvdb_season) : undefined;
  const rawTvdbE = query.tvdb_episode ? Number(query.tvdb_episode) : undefined;
  const targetSeason = rawTvdbS && !isNaN(rawTvdbS) && rawTvdbS > 0 ? rawTvdbS : season;
  const targetEpisode = rawTvdbE && !isNaN(rawTvdbE) && rawTvdbE > 0 ? rawTvdbE : episode;
  const defaultLanguage = query.default_language?.trim().toLowerCase();
  const originalLanguage = (query.original_language || query.orig_lang)?.trim().toLowerCase();

  if (mediaType === 'tv' && (!targetSeason || !targetEpisode || isNaN(targetSeason) || isNaN(targetEpisode))) {
    return c.json(
      { error: 'For tv media_type, both "season" and "episode" query parameters are required.' },
      400
    );
  }

  const isSSE =
    c.req.query('sse') === 'true' ||
    (c.req.header('Accept')?.includes('text/event-stream') ?? false);

  const cacheKey = `https://cache.internal/v2/streams/${mediaType}/${imdbId}/${targetSeason || 0}/${targetEpisode || 0}/${defaultLanguage || ''}/${originalLanguage || ''}`;
  const cacheService = new CacheService();

  const trace = c.get('trace');
  const isRefresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';

  if (isSSE) {
    return streamSSE(c, async (stream) => {
      const streamsService = new StreamsService(c.env);
      const tFetch = Date.now();
      try {
        const cached = isRefresh ? null : await cacheService.get<StreamsResponse>(cacheKey);
        if (cached) {
          if (trace) trace.add('cache: HIT');
          await stream.writeSSE({
            event: 'done',
            data: JSON.stringify(cached),
          });
          return;
        }

        const data = await streamsService.getStreams({
          imdbId,
          mediaType,
          season: targetSeason,
          episode: targetEpisode,
          defaultLanguage,
          originalLanguage,
          onProgress: async (progress) => {
            await stream.writeSSE({
              event: 'progress',
              data: JSON.stringify(progress),
            });
          },
        });

        if (trace) trace.add(`streams: ${data.streams.length} links ${Date.now() - tFetch}ms`);
        if (data.streams.length > 0) deferCacheWrite(c, cacheService.set(cacheKey, data, 900));

        await stream.writeSSE({
          event: 'done',
          data: JSON.stringify(data),
        });
      } catch (err: any) {
        await stream.writeSSE({
          event: 'error',
          data: JSON.stringify({ error: err?.message || 'Failed to resolve streams' }),
        });
      }
    });
  }

  const tCache = Date.now();
  const cached = isRefresh ? null : await cacheService.get<StreamsResponse>(cacheKey);
  if (trace) trace.add(`cache: ${cached ? 'HIT' : 'MISS'} ${Date.now() - tCache}ms`);
  
  if (cached) return c.json(cached);

  const streamsService = new StreamsService(c.env);
  const tFetch = Date.now();
  const data = await streamsService.getStreams({
    imdbId,
    mediaType,
    season: targetSeason,
    episode: targetEpisode,
    defaultLanguage,
    originalLanguage,
  });
  if (trace) trace.add(`streams: ${data.streams.length} links ${Date.now() - tFetch}ms`);

  if (data.streams.length > 0) deferCacheWrite(c, cacheService.set(cacheKey, data, 900));

  return c.json(data);
});
