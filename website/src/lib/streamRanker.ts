import type {
  EvaluatedStream,
  RankedStreamsResult,
  StreamKind,
  StreamMetrics,
  StreamSource,
} from '../types/api';
import { loadSettings } from './settings';

const SIZE_REGEX = /(\d+(?:\.\d+)?)\s*(GB|GiB|MB|MiB)/i;
const FORBIDDEN_HEADER_KEYS = new Set(['referer', 'origin', 'cookie']);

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

  const hdrs = stream.headers || {};
  const lockedHeader = Object.keys(hdrs).find((k) => FORBIDDEN_HEADER_KEYS.has(k.toLowerCase()));
  if (lockedHeader) {
    return {
      ...stream,
      kind: 'external',
      browserCompatible: false,
      incompatibilityReason: `Requires ${lockedHeader} header (external player only)`,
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

async function checkStreamHealthBrowser(stream: EvaluatedStream, timeoutMs = 1200): Promise<EvaluatedStream> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const headers: Record<string, string> = {};
    if (stream.kind !== 'hls') headers['Range'] = 'bytes=0-1023';

    const res = await fetch(stream.url, { headers, signal: controller.signal });
    clearTimeout(timer);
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
): Promise<StreamMetrics | null> {
  const controller = new AbortController();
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
      controller.abort();
      return { ttfbMs: 9999, throughputMbPerSec: 0, estimatedBitrateMbPerSec: 0, headroomRatio: 0, isQualified: false, bytesTransferred: 0, explicitError: 'HTML Challenge' };
    }

    if (res.status >= 400 && res.status !== 416) {
      clearTimeout(timer);
      controller.abort();
      return { ttfbMs: 9999, throughputMbPerSec: 0, estimatedBitrateMbPerSec: 0, headroomRatio: 0, isQualified: false, bytesTransferred: 0, explicitError: `HTTP ${res.status}` };
    }

    const targetBytes = isManifest ? 16384 : 65536;
    let totalBytes = 0;

    if (res.body) {
      const reader = res.body.getReader();
      while (true) {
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
    if (totalBytes <= 0) return null;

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
    return null;
  }
}

export async function rankStreamsForBrowser(
  rawStreams: StreamSource[],
  options?: {
    runtimeMinutes?: number;
    maxProbes?: number;
    targetQualified?: number;
    onProgress?: (message: string) => void;
  },
): Promise<RankedStreamsResult> {
  const classified = rawStreams.map(classifyStream);
  const externalOnlyStreams = classified.filter((s) => !s.browserCompatible);
  const candidates = classified.filter((s) => s.browserCompatible).sort(comparePreProbe);

  if (!candidates.length) {
    return { topStream: null, playableStreams: [], fallbackStreams: [], externalOnlyStreams, failedStreams: [] };
  }

  options?.onProgress?.(`Checking ${candidates.length} browser-compatible streams…`);
  const healthResults = await Promise.all(candidates.map((s) => checkStreamHealthBrowser(s)));

  const healthy = healthResults.filter((s) => !s.isFailed);
  const failedStreams = healthResults.filter((s) => s.isFailed);

  const pool = (healthy.length ? healthy : candidates).slice(0, options?.maxProbes ?? 6);
  const targetQualified = options?.targetQualified ?? 3;
  const qualified: EvaluatedStream[] = [];
  const probed: EvaluatedStream[] = [];

  options?.onProgress?.('Measuring stream speed for instant playback…');

  for (let i = 0; i < pool.length; i += 2) {
    if (qualified.length >= targetQualified) break;
    const batch = pool.slice(i, i + 2);
    const metricsBatch = await Promise.all(batch.map((s) => probeStreamBrowser(s, options?.runtimeMinutes)));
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

export function buildExternalPlayerUrls(url: string) {
  const isAndroid = typeof navigator !== 'undefined' && /android/i.test(navigator.userAgent);
  const stripped = url.replace(/^https?:\/\//i, '');
  const vlcUrl = `vlc://${url}`;
  const androidIntentUrl = isAndroid
    ? `intent://${stripped}#Intent;action=android.intent.action.VIEW;type=video/*;end`
    : vlcUrl;
  return { vlcUrl, androidIntentUrl, isAndroid };
}
