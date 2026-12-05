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
