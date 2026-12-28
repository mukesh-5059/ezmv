import type {
  EmbedBatch,
  EmbedProvider,
  EvaluatedStream,
  ExternalPlayerId,
  MediaType,
  RankedStreamsResult,
  StreamKind,
  StreamMetrics,
  StreamSource,
} from '../types';
import { loadSettings } from './settings';

const SIZE_REGEX = /(\d+(?:\.\d+)?)\s*(GB|GiB|MB|MiB)/i;
const FORBIDDEN_HEADER_KEYS = new Set(['referer', 'origin', 'cookie', 'host']);

export function getBlockedRequestHeader(headers?: Record<string, string>): string | undefined {
  if (!headers) return undefined;
  return Object.keys(headers).find((k) => {
    const lower = k.toLowerCase();
    return FORBIDDEN_HEADER_KEYS.has(lower) || lower.startsWith('sec-') || lower.startsWith('proxy-');
  });
}

export function parseSizeBytes(text?: string | null): number | null {
  if (!text) return null;
  const match = SIZE_REGEX.exec(text);
  if (!match) return null;
  const val = Number(match[1]);
  if (Number.isNaN(val)) return null;
  const unit = match[2].toUpperCase();
  if (unit.includes('G')) return Math.round(val * 1024 * 1024 * 1024);
  if (unit.includes('M')) return Math.round(val * 1024 * 1024);
  return null;
}

export function formatBytes(bytes?: number | null): string {
  if (!bytes || bytes <= 0) return '';
  const gb = bytes / (1024 * 1024 * 1024);
  if (gb >= 1) return `${gb.toFixed(2)} GB`;
  const mb = bytes / (1024 * 1024);
  return `${Math.round(mb)} MB`;
}

export function estimateBitrateMbPerSec(stream: StreamSource, runtimeMinutes?: number): number {
  const runtimeSec = runtimeMinutes && runtimeMinutes > 0 ? runtimeMinutes * 60 : 7200;
  let sizeBytes = stream.size_bytes;
  if (!sizeBytes || sizeBytes <= 0) {
    sizeBytes = parseSizeBytes(`${stream.filename ?? ''} ${stream.formatted_size ?? ''}`) ?? undefined;
  }
  if (sizeBytes && sizeBytes > 50 * 1024 * 1024) {
    return sizeBytes / (1024 * 1024) / runtimeSec;
  }
  const q = stream.quality.toLowerCase();
  if (q.includes('4k') || q.includes('2160')) return 2.5;
  if (q.includes('1080')) return 0.75;
  if (q.includes('720')) return 0.35;
  if (q.includes('480') || q.includes('sd')) return 0.15;
  return 0.5;
}

function qualityRank(quality: string): number {
  const q = quality.toLowerCase();
  if (q.includes('4k') || q.includes('2160')) return 4;
  if (q.includes('1080')) return 3;
  if (q.includes('720')) return 2;
  if (q.includes('480') || q.includes('sd')) return 1;
  return 0;
}

function kindRank(kind: StreamKind): number {
  if (kind === 'hls') return 3;
  if (kind === 'native') return 2;
  if (kind === 'mkv') return 1;
  return 0;
}

export function classifyStream(stream: StreamSource): EvaluatedStream {
  const lowerUrl = (stream.url || '').toLowerCase();
  const lowerFile = (stream.filename || '').toLowerCase();

  if (!lowerUrl.startsWith('http')) {
    return { ...stream, kind: 'external', browserCompatible: false, incompatibilityReason: 'Unsupported link scheme' };
  }

  if (
    lowerUrl.includes('/embed/') ||
    lowerUrl.includes('streamtape.com/e/') ||
    lowerUrl.includes('doodstream.com/d/') ||
    lowerUrl.includes('dood.to/d/') ||
    lowerUrl.includes('dood.so/d/')
  ) {
    return { ...stream, kind: 'external', browserCompatible: false, incompatibilityReason: 'Web embed page' };
  }

  const lockedHeader = getBlockedRequestHeader(stream.headers);
  if (lockedHeader) {
    return {
      ...stream,
      kind: 'external',
      browserCompatible: false,
      incompatibilityReason: `Requires ${lockedHeader} header (blocked in browser)`,
    };
  }

  if (lowerUrl.includes('.avi') || lowerUrl.includes('.wmv') || lowerUrl.includes('.flv') || lowerFile.endsWith('.avi')) {
    return { ...stream, kind: 'external', browserCompatible: false, incompatibilityReason: 'Unsupported container' };
  }

  if (lowerUrl.includes('.m3u8') || lowerFile.endsWith('.m3u8')) {
    return { ...stream, kind: 'hls', browserCompatible: true };
  }

  if (lowerUrl.includes('.mkv') || lowerFile.endsWith('.mkv')) {
    return { ...stream, kind: 'mkv', browserCompatible: true };
  }

  return { ...stream, kind: 'native', browserCompatible: true };
}

function preferredQualityScore(stream: StreamSource): number {
  const pref = loadSettings().preferredQuality;
  if (pref === 'Auto') return 0;
  const target = qualityRank(pref);
  const actual = qualityRank(stream.quality);
  if (actual === target) return -20;
  return Math.abs(actual - target) * 5;
}

function comparePreProbe(a: EvaluatedStream, b: EvaluatedStream): number {
  const kCmp = kindRank(b.kind) - kindRank(a.kind);
  if (kCmp !== 0) return kCmp;

  const prefCmp = preferredQualityScore(a) - preferredQualityScore(b);
  if (prefCmp !== 0) return prefCmp;

  const pCmp = (a.priority ?? 100) - (b.priority ?? 100);
  if (pCmp !== 0) return pCmp;

  return qualityRank(b.quality) - qualityRank(a.quality);
}

function compareEvaluated(a: EvaluatedStream, b: EvaluatedStream): number {
  const kCmp = kindRank(b.kind) - kindRank(a.kind);
  if (kCmp !== 0) return kCmp;

  const aSpeed = a.metrics?.headroomRatio;
  const bSpeed = b.metrics?.headroomRatio;

  if (aSpeed !== undefined && bSpeed !== undefined) {
    const aQual = aSpeed >= 1.4;
    const bQual = bSpeed >= 1.4;
    if (aQual && bQual) {
      const pCmp = (a.priority ?? 100) - (b.priority ?? 100);
      if (pCmp !== 0) return pCmp;
      return bSpeed - aSpeed;
    }
    if (aQual !== bQual) return aQual ? -1 : 1;
    if (aSpeed !== bSpeed) return bSpeed - aSpeed;
  } else if (aSpeed !== undefined) {
    return aSpeed > 0 ? -1 : 1;
  } else if (bSpeed !== undefined) {
    return bSpeed > 0 ? 1 : -1;
  }

  return comparePreProbe(a, b);
}

async function checkStreamHealthBrowser(
  stream: EvaluatedStream,
  timeoutMs = 1200,
  outerSignal?: AbortSignal,
): Promise<EvaluatedStream> {
  if (outerSignal?.aborted) return stream;
  const controller = new AbortController();
  const onAbort = () => controller.abort();
  outerSignal?.addEventListener('abort', onAbort, { once: true });
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const headers: Record<string, string> = {};
    if (stream.kind !== 'hls') headers['Range'] = 'bytes=0-1023';

    const res = await fetch(stream.url, { headers, signal: controller.signal });
    clearTimeout(timer);
    outerSignal?.removeEventListener('abort', onAbort);
    controller.abort();

    if (res.status >= 400 && res.status !== 416) {
      return { ...stream, isFailed: true, failureReason: `HTTP ${res.status}` };
    }
    const ct = (res.headers.get('content-type') || '').toLowerCase();
    if (ct.includes('text/html') || ct.includes('application/xhtml+xml')) {
      return { ...stream, isFailed: true, failureReason: 'HTML Challenge' };
    }
    if (ct.includes('matroska') && stream.kind === 'native') {
      return { ...stream, kind: 'mkv' };
    }
    return stream;
  } catch (err) {
    clearTimeout(timer);
    outerSignal?.removeEventListener('abort', onAbort);
    if (err instanceof DOMException && err.name === 'AbortError') return stream;
    if (stream.kind === 'hls') {
      return { ...stream, isFailed: true, failureReason: 'CORS or Network Blocked' };
    }
    return stream;
  }
}

async function probeStreamBrowser(
  stream: EvaluatedStream,
  runtimeMinutes?: number,
  timeoutMs = 2500,
  outerSignal?: AbortSignal,
): Promise<StreamMetrics | null> {
  if (outerSignal?.aborted) return null;
  const controller = new AbortController();
  const onAbort = () => controller.abort();
  outerSignal?.addEventListener('abort', onAbort, { once: true });
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  const started = performance.now();

  try {
    const isManifest = stream.kind === 'hls';
    const headers: Record<string, string> = {};
    if (!isManifest) headers['Range'] = 'bytes=0-65535';

    const res = await fetch(stream.url, { headers, signal: controller.signal });
    const ttfbMs = Math.round(performance.now() - started);

    const ct = (res.headers.get('content-type') || '').toLowerCase();
    if (ct.includes('text/html')) {
      clearTimeout(timer);
      outerSignal?.removeEventListener('abort', onAbort);
      controller.abort();
      return { ttfbMs: 9999, throughputMbPerSec: 0, estimatedBitrateMbPerSec: 0, headroomRatio: 0, isQualified: false, bytesTransferred: 0, explicitError: 'HTML Challenge' };
    }

    if (res.status >= 400 && res.status !== 416) {
      clearTimeout(timer);
      outerSignal?.removeEventListener('abort', onAbort);
      controller.abort();
      return { ttfbMs: 9999, throughputMbPerSec: 0, estimatedBitrateMbPerSec: 0, headroomRatio: 0, isQualified: false, bytesTransferred: 0, explicitError: `HTTP ${res.status}` };
    }

    const targetBytes = isManifest ? 16384 : 65536;
    let totalBytes = 0;

    if (res.body) {
      const reader = res.body.getReader();
      while (true) {
        if (outerSignal?.aborted) {
          reader.cancel().catch(() => {});
          break;
        }
        const { value, done } = await reader.read();
        if (done) break;
        if (value) totalBytes += value.byteLength;
        if (totalBytes >= targetBytes) {
          reader.cancel().catch(() => {});
          break;
        }
      }
    } else {
      const buf = await res.arrayBuffer();
      totalBytes = buf.byteLength;
    }

    clearTimeout(timer);
    outerSignal?.removeEventListener('abort', onAbort);
    if (outerSignal?.aborted || totalBytes <= 0) return null;

    const downloadSec = Math.max((performance.now() - started - ttfbMs) / 1000, 0.001);
    const throughputMbPerSec = totalBytes / (1024 * 1024) / downloadSec;
    const bitrate = estimateBitrateMbPerSec(stream, runtimeMinutes);
    const headroom = bitrate > 0 ? throughputMbPerSec / bitrate : 1.0;

    const totalSize = stream.size_bytes ?? parseSizeBytes(`${stream.filename ?? ''} ${stream.formatted_size ?? ''}`) ?? 0;
    const minHeadroom = stream.kind === 'mkv' && totalSize > 4 * 1024 * 1024 * 1024 ? 2.0 : 1.4;
    const isQualified = ttfbMs <= 2000 && headroom >= minHeadroom;

    return {
      ttfbMs,
      throughputMbPerSec,
      estimatedBitrateMbPerSec: bitrate,
      headroomRatio: headroom,
      isQualified,
      bytesTransferred: totalBytes,
    };
  } catch {
    clearTimeout(timer);
    outerSignal?.removeEventListener('abort', onAbort);
    return null;
  }
}

export async function rankStreamsForBrowser(
  rawStreams: StreamSource[],
  options?: {
    runtimeMinutes?: number;
    maxProbes?: number;
    targetQualified?: number;
    signal?: AbortSignal;
    onProgress?: (message: string) => void;
  },
): Promise<RankedStreamsResult> {
  const visibleStreams = rawStreams.filter((s) => !getBlockedRequestHeader(s.headers));
  const classified = visibleStreams.map(classifyStream);
  const externalOnlyStreams = classified.filter((s) => !s.browserCompatible);
  const candidates = classified.filter((s) => s.browserCompatible).sort(comparePreProbe);

  if (!candidates.length || options?.signal?.aborted) {
    return { topStream: null, playableStreams: [], fallbackStreams: [], externalOnlyStreams, failedStreams: [] };
  }

  options?.onProgress?.(`Checking ${candidates.length} browser-compatible streams…`);
  const healthResults = await Promise.all(candidates.map((s) => checkStreamHealthBrowser(s, 1200, options?.signal)));
  if (options?.signal?.aborted) {
    return { topStream: null, playableStreams: [], fallbackStreams: [], externalOnlyStreams, failedStreams: [] };
  }

  const healthy = healthResults.filter((s) => !s.isFailed);
  const failedStreams = healthResults.filter((s) => s.isFailed);

  const pool = (healthy.length ? healthy : candidates).slice(0, options?.maxProbes ?? 6);
  const targetQualified = options?.targetQualified ?? 3;
  const qualified: EvaluatedStream[] = [];
  const probed: EvaluatedStream[] = [];

  options?.onProgress?.('Measuring stream speed for instant playback…');

  for (let i = 0; i < pool.length; i += 2) {
    if (qualified.length >= targetQualified || options?.signal?.aborted) break;
    const batch = pool.slice(i, i + 2);
    const metricsBatch = await Promise.all(batch.map((s) => probeStreamBrowser(s, options?.runtimeMinutes, 2500, options?.signal)));
    batch.forEach((stream, idx) => {
      const m = metricsBatch[idx];
      if (!m) {
        probed.push(stream);
        return;
      }
      if (m.explicitError) {
        failedStreams.push({ ...stream, isFailed: true, failureReason: m.explicitError, metrics: m });
        return;
      }
      const enriched: EvaluatedStream = { ...stream, metrics: m };
      probed.push(enriched);
      if (m.isQualified) qualified.push(enriched);
    });
  }

  const probedUrls = new Set(probed.map((s) => s.url));
  const failedUrls = new Set(failedStreams.map((s) => s.url));
  const remainingHealthy = healthy.filter((s) => !probedUrls.has(s.url) && !failedUrls.has(s.url));

  const orderedPlayable = [...probed.sort(compareEvaluated), ...remainingHealthy.sort(comparePreProbe)];
  const topStream = orderedPlayable[0] ?? null;
  const fallbackStreams = orderedPlayable.slice(1);

  return {
    topStream,
    playableStreams: orderedPlayable,
    fallbackStreams,
    externalOnlyStreams,
    failedStreams,
  };
}

const DEFAULT_EMBED_PROVIDERS: EmbedProvider[] = [
  { id: 'nikastream', provider: 'NikaStream (Anime)', tier: 'core', bias: 'anime', tags: ['anime', 'sub-dub', 'anilist'], description: 'Dedicated AniList/MAL anime embed player with sub/dub audio.', movieTemplate: 'https://nikastream.blog/embed/ani/{anilistId}/1/sub', tvTemplate: 'https://nikastream.blog/embed/ani/{anilistId}/{e}/sub' },
  { id: 'vidcloud-anime', provider: 'VidCloud (Anime)', tier: 'core', bias: 'anime', tags: ['anime', 'sub-dub', 'anilist'], description: 'Dedicated AniList anime JWPlayer embed (AniXo).', movieTemplate: 'https://vidcloud.sbs/embed/ani/{anilistId}/1?track=sub', tvTemplate: 'https://vidcloud.sbs/embed/ani/{anilistId}/{e}?track=sub' },
  { id: 'aniflow', provider: 'AniFlow (Anime)', tier: 'core', bias: 'anime', tags: ['anime', 'sub-dub', 'anilist'], description: 'Dedicated AniList/MAL anime embed player with sub/dub audio.', movieTemplate: 'https://api.aniflow.cc/embed/anime/ani/{anilistId}/1', tvTemplate: 'https://api.aniflow.cc/embed/anime/ani/{anilistId}/{e}' },
  { id: 'embedheaven-anime', provider: 'EmbedHeaven (Anime)', tier: 'core', bias: 'anime', tags: ['anime', 'anilist'], description: 'Dedicated AniList anime embed player.', movieTemplate: 'https://www.embedheaven.st/anime/{anilistId}/1', tvTemplate: 'https://www.embedheaven.st/anime/{anilistId}/{e}' },
  { id: 'vidbolt', provider: 'VidBolt', tier: 'core', bias: 'global', tags: ['anime', 'indian-audio', 'multi-audio'], description: 'TMDB player with Hindi, Tamil & English multi-audio tracks.', movieTemplate: 'https://vidbolt.xyz/movie/{id}?autoPlay=true', tvTemplate: 'https://vidbolt.xyz/tv/{id}/{s}/{e}?autoPlay=true' },
  { id: 'moviesnexus', provider: 'MoviesNexus', tier: 'core', bias: 'asian-friendly', tags: ['asian-drama', 'multi-audio', 'subtitles'], description: 'TMDB K-drama/C-drama & global embed player with multi-audio.', movieTemplate: 'https://www.moviesnexus.fun/movie/{id}', tvTemplate: 'https://www.moviesnexus.fun/tv/{id}/{s}/{e}' },
  { id: 'thugtv', provider: 'ThugTV', tier: 'core', bias: 'global', tags: ['indian-audio', 'multi-audio', 'subtitles'], description: 'Multi-server embed with Hindi, Tamil & Telugu dubs where available.', movieTemplate: 'https://embed.thugtv.cc/movie/{id}', tvTemplate: 'https://embed.thugtv.cc/tv/{id}/{s}/{e}' },
  { id: 'vidrift', provider: 'VidRift', tier: 'core', bias: 'global', tags: ['anime', 'multi-server'], description: 'TMDB movie, TV & anime embed player.', movieTemplate: 'https://embed.vidrift.net/embed/movie/{id}', tvTemplate: 'https://embed.vidrift.net/embed/tv/{id}/{s}/{e}' },
  { id: 'vidfast', provider: 'VidFast', tier: 'core', bias: 'global', tags: ['multi-server', 'hls'], description: 'Multi-server TMDB/IMDb HLS embed player.', movieTemplate: 'https://vidfast.vc/movie/{id}?autoPlay=true', tvTemplate: 'https://vidfast.vc/tv/{id}/{s}/{e}?autoPlay=true' },
  { id: 'vidlink', provider: 'VidLink', tier: 'core', bias: 'global', tags: ['multi-server', 'hls'], description: 'Multi-server TMDB HLS embed player.', movieTemplate: 'https://vidlink.pro/movie/{id}', tvTemplate: 'https://vidlink.pro/tv/{id}/{s}/{e}' },
  { id: 'vidnest', provider: 'VidNest', tier: 'core', bias: 'global', tags: ['anime', 'probation'], description: 'TMDB movie/TV/anime embed player.', movieTemplate: 'https://vidnest.fun/movie/{id}', tvTemplate: 'https://vidnest.fun/tv/{id}/{s}/{e}' },
  { id: 'vidup', provider: 'VidUp', tier: 'core', bias: 'global', tags: ['multi-server', 'hls'], description: 'Multi-server TMDB HLS embed player.', movieTemplate: 'https://vidup.to/movie/{id}', tvTemplate: 'https://vidup.to/tv/{id}/{s}/{e}' },
  { id: 'vidcore', provider: 'VidCore', tier: 'core', bias: 'global', tags: ['multi-server', 'hls'], description: 'Multi-server TMDB HLS embed player.', movieTemplate: 'https://vidcore.to/movie/{id}', tvTemplate: 'https://vidcore.to/tv/{id}/{s}/{e}' },
  { id: 'primesrc', provider: 'PrimeSrc', tier: 'core', bias: 'global', tags: ['aggregator'], description: 'TMDB movie & TV aggregator embed.', movieTemplate: 'https://primesrc.me/embed/movie?tmdb={id}', tvTemplate: 'https://primesrc.me/embed/tv?tmdb={id}&season={s}&episode={e}' },
  { id: 'hexa', provider: 'Hexa', tier: 'core', bias: 'global', tags: ['multi-server'], description: 'TMDB movie & TV embed player.', movieTemplate: 'https://hexa.su/watch/movie/{id}', tvTemplate: 'https://hexa.su/watch/tv/{id}/{s}/{e}' },
  { id: '2embed-cc', provider: '2embed.cc', tier: 'core', bias: 'global', tags: ['asian-drama', 'high-quality', 'cf-gated'], description: 'High-quality aggregator (strong Asian drama & global coverage); Cloudflare-gated server-side.', movieTemplate: 'https://www.2embed.cc/embed/{id}', tvTemplate: 'https://www.2embed.cc/embedtv/{id}&s={s}&e={e}' },
  { id: 'vidsrc-to', provider: 'vidsrc.to', tier: 'core', bias: 'global', tags: ['cf-gated', 'imdb-fallback'], description: 'VidSrc.to direct iframe embed.', movieTemplate: 'https://vidsrc.to/embed/movie/{id}', tvTemplate: 'https://vidsrc.to/embed/tv/{id}/{s}/{e}' },
  { id: 'vidsrc-su', provider: 'VidSrc.su', tier: 'core', bias: 'global', tags: ['imdb-fallback'], description: 'VidSrc.su mirror for movies and TV.', movieTemplate: 'https://vidsrc.su/embed/movie/{id}', tvTemplate: 'https://vidsrc.su/embed/tv/{id}/{s}/{e}' },
  { id: 'vidsrc-mov', provider: 'VidSrc.mov', tier: 'core', bias: 'global', tags: ['imdb-fallback'], description: 'VidSrc.mov wrapper embed.', movieTemplate: 'https://vidsrc.mov/embed/movie/{id}', tvTemplate: 'https://vidsrc.mov/embed/tv/{id}/{s}/{e}' },
  { id: 'vidsrc-fyi', provider: 'VidSrc.fyi', tier: 'core', bias: 'global', tags: ['imdb-fallback'], description: 'VidSrc.fyi wrapper embed.', movieTemplate: 'https://vidsrc.fyi/embed/movie/{id}', tvTemplate: 'https://vidsrc.fyi/embed/tv/{id}/{s}/{e}' },
  { id: 'braflix', provider: 'Braflix', tier: 'extras', bias: 'global', tags: ['multi-server'], description: 'TMDB/IMDb fallback; anime mirrors sometimes serve AnimeHeaven stub clips.', movieTemplate: 'https://braflix.dev/embed/movie/{id}', tvTemplate: 'https://braflix.dev/embed/tv/{id}/{s}/{e}' },
  { id: 'autoembed-co', provider: 'autoembed.co', tier: 'extras', bias: 'asian-friendly', tags: ['asian-drama', 'anime', 'subtitles'], description: 'Multi-language subs across Asian drama and anime catalogs.', movieTemplate: 'https://autoembed.me/movie/tmdb/{id}', tvTemplate: 'https://autoembed.me/tv/tmdb/{id}-{s}-{e}' },
  { id: 'smashystream', provider: 'SmashyStream', tier: 'extras', bias: 'asian-friendly', tags: ['fuzzy-search'], description: 'Broad K-drama catalog, but uses title-based search internally (may mismatch titles).', movieTemplate: 'https://anyembed.xyz/embed/tmdb-movie-{id}', tvTemplate: 'https://anyembed.xyz/embed/tmdb-tv-{id}-{s}-{e}' },
];

export interface BuildEmbedParams {
  imdbId?: string;
  tmdbId?: number | null;
  anilistId?: number | null;
  malId?: number | null;
  mediaType: MediaType;
  season?: number;
  episode?: number;
  animeEpisode?: number;
  genres?: Array<string | { slug?: string; name: string }>;
  originalLanguage?: string | null;
  failedEmbedIds?: string[];
  providers?: EmbedProvider[];
}

const ASIAN_LANGS = new Set(['ko', 'zh', 'ja', 'th', 'id', 'tl', 'vi']);
const INDIAN_LANGS = new Set(['hi', 'ta', 'te', 'ml', 'kn', 'bn', 'mr', 'pa']);
const ANIME_SCORES: Record<string, number> = { nikastream: 48, 'vidcloud-anime': 44, aniflow: 42, 'embedheaven-anime': 38, vidbolt: 26, vidnest: 22, 'autoembed-co': 20, vidrift: 18, vidfast: 14, vidlink: 14, braflix: -12, smashystream: -40 };
const ASIAN_SCORES: Record<string, number> = { moviesnexus: 40, '2embed-cc': 38, vidbolt: 30, 'autoembed-co': 26, vidrift: 20, vidnest: 14, hexa: 12, primesrc: 10, smashystream: -40 };
const INDIAN_SCORES: Record<string, number> = { vidbolt: 52, thugtv: 32, moviesnexus: 24, vidfast: 18, vidlink: 18, '2embed-cc': 16, smashystream: -40 };
const GLOBAL_SCORES: Record<string, number> = { vidbolt: 30, vidfast: 24, vidlink: 22, thugtv: 18, '2embed-cc': 18, hexa: 16, primesrc: 16, vidrift: 14, vidup: 14, vidcore: 14, 'vidsrc-to': 12, braflix: 8, smashystream: -40 };

export function buildEmbedBatches(params: BuildEmbedParams): EmbedBatch[] {
  const id = params.tmdbId ? String(params.tmdbId) : params.imdbId?.startsWith('tt') ? params.imdbId : '';
  const hasAnimeIds = Boolean(params.anilistId || params.malId);
  if (!id && !hasAnimeIds) return [];

  const isTv = params.mediaType === 'tv';
  const s = String(params.season || 1);
  const e = String(params.episode || 1);
  const animeEp = String(params.animeEpisode ?? params.episode ?? 1);
  const lang = (params.originalLanguage || '').toLowerCase();
  const genres = (params.genres || []).map((g) => (typeof g === 'string' ? g : g.name).toLowerCase());
  const isAnime = genres.includes('anime') || (genres.includes('animation') && (lang === 'ja' || hasAnimeIds));
  const isAsianDrama = !isAnime && ASIAN_LANGS.has(lang);
  const isIndian = !isAnime && !isAsianDrama && INDIAN_LANGS.has(lang);
  const failed = new Set(params.failedEmbedIds || []);
  const providers = params.providers?.length ? params.providers : DEFAULT_EMBED_PROVIDERS;

  const scored = providers
    .map((p, idx) => {
      const tpl = isTv ? p.tvTemplate : p.movieTemplate;
      const isAnilistTpl = tpl.includes('{anilistId}');
      if (isAnilistTpl) {
        if (!isAnime || !hasAnimeIds) return null;
      } else if (!id || (!params.tmdbId && !p.id.startsWith('vidsrc') && p.id !== 'braflix')) {
        return null;
      }

      let url = tpl;
      if (isAnilistTpl) {
        if (params.anilistId) url = url.replaceAll('{anilistId}', String(params.anilistId));
        else if (params.malId) url = url.replaceAll('/ani/{anilistId}', `/mal/${params.malId}`).replaceAll('{anilistId}', String(params.malId));
      }
      url = url.replaceAll('{id}', id).replaceAll('{s}', s).replaceAll('{e}', isAnilistTpl ? animeEp : e);

      const isDemoted = failed.has(p.id);
      const healthBonus = p.health?.status === 'ok' ? 10 : p.health?.status === 'degraded' ? -18 : 0;
      const contextScores = isAnime ? ANIME_SCORES : isAsianDrama ? ASIAN_SCORES : isIndian ? INDIAN_SCORES : GLOBAL_SCORES;
      const contextBonus = contextScores[p.id] ?? 0;
      const tierBonus = p.tier === 'core' ? 14 : 4;
      const score =
        (isDemoted ? -300 : 0) +
        tierBonus +
        contextBonus +
        healthBonus -
        idx * 0.1;

      let reason: string | undefined;
      if (isDemoted) reason = 'Demoted';
      else if (isAnime && (p.bias === 'anime' || p.bias === 'asian-friendly' || p.tags?.includes('anime'))) reason = 'Anime pick';
      else if (isAsianDrama && (p.bias === 'asian-friendly' || p.tags?.includes('asian-drama'))) reason = 'Asian drama pick';
      else if (isIndian && p.tags?.includes('indian-audio')) reason = 'Indian audio';
      else if (p.tags?.includes('high-quality')) reason = 'High quality';

      const stream: EvaluatedStream = {
        url,
        quality: 'Auto',
        provider: p.provider,
        priority: 200 + idx,
        languages: ['English'],
        kind: 'embed',
        browserCompatible: true,
        embedProviderId: p.id,
        embedTier: p.tier,
        embedBias: p.bias,
        embedTags: p.tags,
        embedHealthStatus: p.health?.status,
        embedRecommendReason: reason,
        embedDescription: p.description,
        isFailed: isDemoted,
        failureReason: isDemoted ? 'Switched away or failed this session' : undefined,
      };
      return { stream, score, isDemoted, p };
    })
    .filter((x): x is NonNullable<typeof x> => x !== null)
    .sort((a, b) => b.score - a.score);

  const healthy = scored.filter((x) => !x.isDemoted && x.p.id !== 'smashystream');
  const recommendedItems = (healthy.length ? healthy : scored).slice(0, 4);
  const recommendedIds = new Set(recommendedItems.map((x) => x.p.id));
  const coreItems = scored.filter((x) => !recommendedIds.has(x.p.id) && !x.isDemoted && x.p.tier === 'core');
  const extrasItems = scored.filter((x) => !recommendedIds.has(x.p.id) && (x.isDemoted || x.p.tier !== 'core'));

  const contextSubtitle = isAnime
    ? 'Best picks for anime'
    : isAsianDrama
      ? 'Top matches for Asian drama'
      : isIndian
        ? 'Top picks with Indian audio'
        : 'Top picks for this title';

  const batches: EmbedBatch[] = [
    {
      id: 'recommended',
      label: 'Recommended',
      subtitle: contextSubtitle,
      defaultOpen: true,
      streams: recommendedItems.map((x) => x.stream),
    },
    {
      id: 'core',
      label: 'Core Mirrors',
      subtitle: 'Primary movie & TV mirrors',
      defaultOpen: false,
      streams: coreItems.map((x) => x.stream),
    },
    {
      id: 'extras',
      label: 'Extras & Fallback',
      subtitle: 'Asian-friendly aggregators & backup mirrors',
      defaultOpen: false,
      streams: extrasItems.map((x) => x.stream),
    },
  ];
  return batches.filter((b) => b.streams.length > 0);
}

export function buildEmbedStreams(params: BuildEmbedParams): EvaluatedStream[] {
  return buildEmbedBatches(params).flatMap((b) => b.streams);
}

export { EXTERNAL_PLAYER_OPTIONS } from '../components/ExternalPlayerSelect';

export interface ExternalPlayerAction {
  label: string;
  shortLabel: string;
  href?: string;
  onLaunch?: () => void;
}

function toBase64Url(value: string): string {
  const bytes = new TextEncoder().encode(value);
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\//g, '_').replace(/\+/g, '-').replace(/=/g, '');
}

function findHeaderValue(headers: Record<string, string> | undefined, target: string): string | undefined {
  if (!headers) return undefined;
  const key = Object.keys(headers).find((k) => k.toLowerCase() === target.toLowerCase());
  return key ? headers[key] : undefined;
}

function downloadM3uPlaylist(stream: StreamSource, title?: string) {
  const safeTitle = (title || 'EzMv Stream').replace(/[\r\n]/g, ' ').trim();
  const referer = findHeaderValue(stream.headers, 'referer');
  const userAgent = findHeaderValue(stream.headers, 'user-agent');
  const lines = ['#EXTM3U', `#EXTINF:-1,${safeTitle}`];
  if (referer) lines.push(`#EXTVLCOPT:http-referrer=${referer}`);
  if (userAgent) lines.push(`#EXTVLCOPT:http-user-agent=${userAgent}`);
  lines.push(stream.url);

  const blob = new Blob([`${lines.join('\n')}\n`], { type: 'audio/x-mpegurl;charset=utf-8' });
  const blobUrl = URL.createObjectURL(blob);
  const a = document.createElement('a');
  const slug = safeTitle.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'stream';
  a.href = blobUrl;
  a.download = `${slug}.m3u`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(blobUrl), 1500);
}

export function getExternalPlayerAction(
  stream: StreamSource,
  options: { player?: ExternalPlayerId; title?: string } = {},
): ExternalPlayerAction {
  const player = options.player || 'auto';
  const title = options.title;
  const isAndroid = typeof navigator !== 'undefined' && /android/i.test(navigator.userAgent);

  if (player === 'auto' && isAndroid) {
    const stripped = stream.url.replace(/^https?:\/\//i, '');
    return {
      label: 'Open Player',
      shortLabel: 'Open',
      href: `intent://${stripped}#Intent;action=android.intent.action.VIEW;type=video/*;end`,
    };
  }

  if (player === 'auto' || player === 'm3u') {
    return {
      label: 'Open (.m3u)',
      shortLabel: '.m3u',
      onLaunch: () => downloadM3uPlaylist(stream, title),
    };
  }

  if (player === 'mpv-handler') {
    const params = new URLSearchParams();
    if (title) params.set('v_title', toBase64Url(title));
    const referer = findHeaderValue(stream.headers, 'referer');
    if (referer) params.set('referrer', toBase64Url(referer));
    const qs = params.toString();
    return {
      label: 'Open mpv',
      shortLabel: 'mpv',
      href: `mpv-handler://play/${toBase64Url(stream.url)}${qs ? `?${qs}` : ''}`,
    };
  }

  if (player === 'iina') {
    return {
      label: 'Open IINA',
      shortLabel: 'IINA',
      href: `iina://weblink?url=${encodeURIComponent(stream.url)}`,
    };
  }

  if (player === 'potplayer') {
    return {
      label: 'Open PotPlayer',
      shortLabel: 'PotPlayer',
      href: `potplayer://${stream.url}`,
    };
  }

  return {
    label: 'Open VLC',
    shortLabel: 'VLC',
    href: `vlc://${stream.url}`,
  };
}
