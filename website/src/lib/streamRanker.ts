import type {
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
  { id: 'vidfast', provider: 'VidFast', tier: 'core', bias: 'global', description: 'Refuses to play inside a sandboxed iframe — load direct.', movieTemplate: 'https://vidfast.pro/movie/{id}?autoPlay=true', tvTemplate: 'https://vidfast.pro/tv/{id}/{s}/{e}?autoPlay=true', sandboxCompatible: false },
  { id: 'vidlink', provider: 'VidLink', tier: 'core', bias: 'global', description: 'Same sandbox-detection behaviour as vidfast.', movieTemplate: 'https://vidlink.pro/movie/{id}', tvTemplate: 'https://vidlink.pro/tv/{id}/{s}/{e}', sandboxCompatible: false },
  { id: 'vidsrc-pm', provider: 'vidsrc.pm', tier: 'core', bias: 'global', description: 'vidsrc family mirror with multi-language subtitle tracks.', movieTemplate: 'https://vidsrc.pm/embed/movie/{id}', tvTemplate: 'https://vidsrc.pm/embed/tv/{id}/{s}/{e}', sandboxCompatible: true },
  { id: '2embed-skin', provider: '2embed.skin', tier: 'core', bias: 'global', description: '', movieTemplate: 'https://www.2embed.skin/embed/{id}', tvTemplate: 'https://www.2embed.skin/embedtv/{id}&s={s}&e={e}', sandboxCompatible: true },
  { id: 'vidsrc-to', provider: 'vidsrc.to', tier: 'core', bias: 'global', description: 'Cloudflare-gated server-side. Load as direct iframe, not via reverse-proxy.', movieTemplate: 'https://vidsrc.to/embed/movie/{id}', tvTemplate: 'https://vidsrc.to/embed/tv/{id}/{s}/{e}', sandboxCompatible: true },
  { id: 'vidsrc-cc', provider: 'vidsrc.cc', tier: 'core', bias: 'global', description: 'Cloudflare-gated server-side. Load as direct iframe.', movieTemplate: 'https://vidsrc.cc/v2/embed/movie/{id}', tvTemplate: 'https://vidsrc.cc/v2/embed/tv/{id}/{s}/{e}', sandboxCompatible: true },
  { id: '2embed-cc', provider: '2embed.cc', tier: 'core', bias: 'global', description: 'Cloudflare-gated server-side. Load as direct iframe.', movieTemplate: 'https://www.2embed.cc/embed/{id}', tvTemplate: 'https://www.2embed.cc/embedtv/{id}&s={s}&e={e}', sandboxCompatible: true },
  { id: 'nontongo', provider: 'nontongo.win', tier: 'extras', bias: 'asian-friendly', description: 'Indonesian-focused. Strongest K-drama / C-drama / J-drama coverage of the extras tier.', movieTemplate: 'https://www.nontongo.win/embed/movie/{id}', tvTemplate: 'https://www.nontongo.win/embed/tv/{id}/{s}/{e}', sandboxCompatible: true },
  { id: 'autoembed-co', provider: 'autoembed.co', tier: 'extras', bias: 'asian-friendly', description: 'Multi-language subs across drama + anime catalogues.', movieTemplate: 'https://autoembed.co/movie/tmdb/{id}', tvTemplate: 'https://autoembed.co/tv/tmdb/{id}-{s}-{e}', sandboxCompatible: true },
  { id: 'moviesapi-to', provider: 'moviesapi.to', tier: 'extras', bias: 'asian-friendly', description: 'Multi-language subs common on dramas + anime.', movieTemplate: 'https://moviesapi.to/movie/{id}', tvTemplate: 'https://moviesapi.to/tv/{id}-{s}-{e}', sandboxCompatible: true },
  { id: 'smashystream', provider: 'smashystream', tier: 'extras', bias: 'asian-friendly', description: 'Aggregator across multiple servers; frequently surfaces Asian-drama uploads.', movieTemplate: 'https://player.smashystream.com/playere.php?tmdb={id}', tvTemplate: 'https://player.smashystream.com/playere.php?tmdb={id}&season={s}&episode={e}', sandboxCompatible: true },
  { id: 'frembed', provider: 'frembed', tier: 'extras', bias: 'global', description: 'French-origin aggregator. Multilingual subtitle coverage including French, Arabic, Spanish.', movieTemplate: 'https://frembed.icu/api/film.php?id={id}', tvTemplate: 'https://frembed.icu/api/serie.php?id={id}&sa={s}&epi={e}', sandboxCompatible: true },
];

export function buildEmbedStreams(params: {
  imdbId?: string;
  tmdbId?: number | null;
  mediaType: MediaType;
  season?: number;
  episode?: number;
  providers?: EmbedProvider[];
}): EvaluatedStream[] {
  const id = params.tmdbId ? String(params.tmdbId) : params.imdbId?.startsWith('tt') ? params.imdbId : '';
  if (!id) return [];

  const isTv = params.mediaType === 'tv';
  const s = String(params.season || 1);
  const e = String(params.episode || 1);
  const providers = params.providers?.length ? params.providers : DEFAULT_EMBED_PROVIDERS;

  return providers
    .filter((p) => (params.tmdbId ? true : p.id.startsWith('vidsrc')))
    .map((p, idx) => {
      const tpl = isTv ? p.tvTemplate : p.movieTemplate;
      const url = tpl.replaceAll('{id}', id).replaceAll('{s}', s).replaceAll('{e}', e);
      return {
        url,
        quality: 'Auto',
        provider: p.provider,
        priority: 200 + idx,
        languages: ['English'],
        kind: 'embed',
        browserCompatible: true,
        sandboxCompatible: p.sandboxCompatible,
        embedProviderId: p.id,
        embedTier: p.tier,
        embedBias: p.bias,
        embedDescription: p.description,
      };
    });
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
