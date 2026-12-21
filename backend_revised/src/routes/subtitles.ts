import { Context, Hono } from 'hono';
import { Bindings, SubtitleTrack, Variables } from '../types';
import { CacheService, deferCacheWrite } from '../services/cache';

export const subtitlesRouter = new Hono<{ Bindings: Bindings; Variables: Variables }>();

const langNames = new Intl.DisplayNames(['en'], { type: 'language' });

async function handleSubtitles(
  c: Context<{ Bindings: Bindings; Variables: Variables }>,
  mediaTypeParam: string,
  imdbId: string,
  seasonParam?: string,
  episodeParam?: string,
  langFilterParam?: string
) {
  if (!imdbId || !imdbId.startsWith('tt'))
    return c.json({ error: 'Missing or invalid imdb_id parameter (must start with "tt")' }, 400);

  const mediaTypeLower = (mediaTypeParam || 'movie').toLowerCase();
  if (mediaTypeLower !== 'movie' && mediaTypeLower !== 'tv')
    return c.json({ error: 'Invalid media_type. Must be "movie" or "tv".' }, 400);

  const mediaType: 'movie' | 'tv' = mediaTypeLower as 'movie' | 'tv';

  const season = seasonParam ? Number(seasonParam) : undefined;
  const episode = episodeParam ? Number(episodeParam) : undefined;

  if (mediaType === 'tv' && (season === undefined || episode === undefined || isNaN(season) || isNaN(episode)))
    return c.json({ error: 'For tv media_type, both "season" and "episode" parameters are required.' }, 400);

  const langFilter = langFilterParam?.trim().toLowerCase();

  const cacheKey = `https://cache.internal/v2/subtitles/${mediaType}/${imdbId}/${season || 0}/${episode || 0}`;
  const cacheService = new CacheService();

  const trace = c.get('trace');
  const isRefresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';
  const tCache = Date.now();
  const cached = isRefresh ? null : await cacheService.get<SubtitleTrack[]>(cacheKey);
  if (trace) trace.add(`cache: ${cached ? 'HIT' : 'MISS'} ${Date.now() - tCache}ms`);
  if (cached) {
    let responseData = cached;
    if (langFilter) {
      responseData = responseData.filter(
        (t) => t.language.toLowerCase() === langFilter
      );
    }
    return c.json(responseData);
  }

  let stremioUrl: string;
  if (mediaType === 'tv' && season && episode)
    stremioUrl = `https://opensubtitles-v3.strem.io/subtitles/series/${imdbId}:${season}:${episode}.json`;
  else stremioUrl = `https://opensubtitles-v3.strem.io/subtitles/movie/${imdbId}.json`;

  let stremioData: any;
  const tSub = Date.now();
  try {
    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 8000);
    const response = await fetch(stremioUrl, { signal: controller.signal });
    clearTimeout(timeoutId);

    if (response.ok) stremioData = await response.json();

  } catch (_) {}

  const rawSubs = Array.isArray(stremioData?.subtitles) ? stremioData.subtitles : [];
  const tracks: SubtitleTrack[] = [];

  for (const sub of rawSubs) {
    if (!sub.url) continue;

    let language = (sub.lang || '').toLowerCase();
    try {
      language = langNames.of(language) || language;
    } catch (_) {}

    const name =
      sub.movieReleaseName ||
      sub.subtitleFileName ||
      sub.releaseGroup ||
      language;
    const popularity = Number(sub.g || 0);

    tracks.push({
      name,
      language,
      url: sub.url,
      popularity,
    });
  }

  tracks.sort((a, b) => b.popularity - a.popularity);
  if (trace) trace.add(`subtitles: ${tracks.length} items ${Date.now() - tSub}ms`);
  deferCacheWrite(c, cacheService.set(cacheKey, tracks, tracks.length > 0 ? 86400 : 1800));

  let responseData = tracks;
  if (langFilter) {
    responseData = responseData.filter(
      (t) => t.language.toLowerCase() === langFilter
    );
  }

  return c.json(responseData);
}

// Path parameter route: GET /api/v1/subtitles/:media_type/:imdb_id
subtitlesRouter.get('/:media_type/:imdb_id', async (c) => {
  return handleSubtitles(
    c,
    c.req.param('media_type'),
    c.req.param('imdb_id'),
    c.req.query('season'),
    c.req.query('episode'),
    c.req.query('language')
  );
});
