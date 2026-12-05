import type { SubtitleTrack } from '../types/api';

const SUBTITLE_LANG_MAP: Record<string, string> = {
  pob: 'Portuguese (Brazil)',
  'pt-br': 'Portuguese (Brazil)',
  'por-br': 'Portuguese (Brazil)',
  pb: 'Portuguese (Brazil)',
  zht: 'Chinese (Traditional)',
  'zh-tw': 'Chinese (Traditional)',
  'zh-hant': 'Chinese (Traditional)',
  zhe: 'Chinese (Simplified)',
  'zh-cn': 'Chinese (Simplified)',
  'zh-hans': 'Chinese (Simplified)',
  chi: 'Chinese',
  zho: 'Chinese',
  eng: 'English',
  en: 'English',
  spa: 'Spanish',
  es: 'Spanish',
  spl: 'Spanish (Latin America)',
  'es-419': 'Spanish (Latin America)',
  fre: 'French',
  fra: 'French',
  fr: 'French',
  ger: 'German',
  deu: 'German',
  de: 'German',
  ita: 'Italian',
  it: 'Italian',
  por: 'Portuguese',
  pt: 'Portuguese',
  dut: 'Dutch',
  nld: 'Dutch',
  nl: 'Dutch',
  rum: 'Romanian',
  ron: 'Romanian',
  ro: 'Romanian',
  rus: 'Russian',
  ru: 'Russian',
  jpn: 'Japanese',
  ja: 'Japanese',
  kor: 'Korean',
  ko: 'Korean',
  ara: 'Arabic',
  ar: 'Arabic',
  hin: 'Hindi',
  hi: 'Hindi',
  tam: 'Tamil',
  ta: 'Tamil',
  tel: 'Telugu',
  te: 'Telugu',
  mal: 'Malayalam',
  ml: 'Malayalam',
  ben: 'Bangla',
  bn: 'Bangla',
  tur: 'Turkish',
  tr: 'Turkish',
  pol: 'Polish',
  pl: 'Polish',
  heb: 'Hebrew',
  he: 'Hebrew',
  gre: 'Greek',
  ell: 'Greek',
  el: 'Greek',
  cze: 'Czech',
  ces: 'Czech',
  cs: 'Czech',
  hun: 'Hungarian',
  hu: 'Hungarian',
  swe: 'Swedish',
  sv: 'Swedish',
  nor: 'Norwegian',
  nob: 'Norwegian',
  no: 'Norwegian',
  dan: 'Danish',
  da: 'Danish',
  fin: 'Finnish',
  fi: 'Finnish',
  ind: 'Indonesian',
  id: 'Indonesian',
  may: 'Malay',
  msa: 'Malay',
  ms: 'Malay',
  vie: 'Vietnamese',
  vi: 'Vietnamese',
  tha: 'Thai',
  th: 'Thai',
  per: 'Persian',
  fas: 'Persian',
  fa: 'Persian',
  ukr: 'Ukrainian',
  uk: 'Ukrainian',
  bul: 'Bulgarian',
  bg: 'Bulgarian',
  hrv: 'Croatian',
  hr: 'Croatian',
  srp: 'Serbian',
  scc: 'Serbian',
  sr: 'Serbian',
  slv: 'Slovenian',
  sl: 'Slovenian',
  slo: 'Slovak',
  slk: 'Slovak',
  sk: 'Slovak',
  est: 'Estonian',
  et: 'Estonian',
  bur: 'Burmese',
  mya: 'Burmese',
  my: 'Burmese',
  sin: 'Sinhala',
  si: 'Sinhala',
  glg: 'Galician',
  gl: 'Galician',
  baq: 'Basque',
  eus: 'Basque',
  alb: 'Albanian',
  sqi: 'Albanian',
  arm: 'Armenian',
  hye: 'Armenian',
  geo: 'Georgian',
  kat: 'Georgian',
  ice: 'Icelandic',
  isl: 'Icelandic',
  mac: 'Macedonian',
  mkd: 'Macedonian',
  mao: 'Maori',
  mri: 'Maori',
  tib: 'Tibetan',
  bod: 'Tibetan',
  wel: 'Welsh',
  cym: 'Welsh',
  und: 'Unknown',
};

const displayNames = typeof Intl !== 'undefined' && 'DisplayNames' in Intl
  ? new Intl.DisplayNames(['en'], { type: 'language' })
  : null;

export function normalizeSubtitleLanguage(raw?: string | null): string {
  const cleaned = (raw || '').trim();
  if (!cleaned) return 'Unknown';
  const key = cleaned.toLowerCase();
  if (SUBTITLE_LANG_MAP[key]) return SUBTITLE_LANG_MAP[key];
  const baseTag = key.split(/[-_]/)[0];
  if (SUBTITLE_LANG_MAP[baseTag]) return SUBTITLE_LANG_MAP[baseTag];
  if (displayNames && /^[a-z]{2,3}(?:-[a-z0-9]{2,4})*$/i.test(cleaned)) {
    try {
      const resolved = displayNames.of(cleaned);
      if (resolved && resolved.toLowerCase() !== key) return resolved;
    } catch {
    }
  }
  return cleaned.charAt(0).toUpperCase() + cleaned.slice(1);
}

export function normalizeAndDedupeSubtitles(tracks: SubtitleTrack[]): SubtitleTrack[] {
  const deduped = new Map<string, SubtitleTrack>();
  for (const track of tracks) {
    if (!track.url) continue;
    const language = normalizeSubtitleLanguage(track.language);
    const name = (track.name || language).trim();
    const key = `${language.toLowerCase()}::${name.toLowerCase()}`;
    const existing = deduped.get(key);
    if (!existing || (track.popularity || 0) > (existing.popularity || 0)) {
      deduped.set(key, { ...track, name, language });
    }
  }
  return Array.from(deduped.values()).sort((a, b) => (b.popularity || 0) - (a.popularity || 0));
}

function parseTimestampMs(ts: string): number {
  const clean = ts.trim().replace(',', '.');
  const parts = clean.split(':');
  if (parts.length !== 3) return 0;
  const h = Number(parts[0]) || 0;
  const m = Number(parts[1]) || 0;
  const s = Number(parts[2]) || 0;
  return Math.round((h * 3600 + m * 60 + s) * 1000);
}

function formatVttTime(ms: number): string {
  const clamped = Math.max(0, ms);
  const hours = Math.floor(clamped / 3600000);
  const mins = Math.floor((clamped % 3600000) / 60000);
  const secs = Math.floor((clamped % 60000) / 1000);
  const millis = clamped % 1000;
  return `${String(hours).padStart(2, '0')}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}.${String(millis).padStart(3, '0')}`;
}

export function srtToWebVtt(srtText: string, delaySeconds = 0): string {
  const normalized = srtText.replace(/\r\n/g, '\n').replace(/\r/g, '\n').trim();
  if (normalized.startsWith('WEBVTT') && delaySeconds === 0) return normalized;

  const shiftMs = Math.round(delaySeconds * 1000);
  const lines = normalized.split('\n');
  const out: string[] = ['WEBVTT', ''];

  const arrowPattern = /^(\d{1,2}:\d{2}:\d{2}[,.]\d{3})\s*-->\s*(\d{1,2}:\d{2}:\d{2}[,.]\d{3})(.*)$/;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (i === 0 && line === 'WEBVTT') continue;
    if (/^\d+$/.test(line) && i + 1 < lines.length && arrowPattern.test(lines[i + 1].trim())) continue;

    const match = arrowPattern.exec(line);
    if (match) {
      const start = formatVttTime(parseTimestampMs(match[1]) + shiftMs);
      const end = formatVttTime(parseTimestampMs(match[2]) + shiftMs);
      out.push(`${start} --> ${end}${match[3] || ''}`);
      continue;
    }

    out.push(lines[i]);
  }

  return out.join('\n');
}

export async function fetchSubtitleAsVttUrl(
  url: string,
  delaySeconds = 0,
  cachedText?: string,
): Promise<{ blobUrl: string; rawText: string }> {
  let rawText = cachedText;
  if (!rawText) {
    const res = await fetch(url);
    if (!res.ok) throw new Error(`Subtitle fetch failed (${res.status})`);
    rawText = await res.text();
  }
  const vtt = srtToWebVtt(rawText, delaySeconds);
  const blob = new Blob([vtt], { type: 'text/vtt;charset=utf-8' });
  return {
    blobUrl: URL.createObjectURL(blob),
    rawText,
  };
}
