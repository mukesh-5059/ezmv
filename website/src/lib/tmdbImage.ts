const TMDB_SIZE_RE = /\/t\/p\/(w\d+|original)\//;

export function tmdbSize(url: string | undefined | null, size: string): string {
  if (!url) return '';
  if (!url.includes('image.tmdb.org/t/p/') || !TMDB_SIZE_RE.test(url)) return url;
  return url.replace(TMDB_SIZE_RE, `/t/p/${size}/`);
}

export function tmdbSrcSet(url: string | undefined | null, widths: number[]): string | undefined {
  if (!url || !url.includes('image.tmdb.org/t/p/') || !TMDB_SIZE_RE.test(url)) return undefined;
  return widths.map((w) => `${url.replace(TMDB_SIZE_RE, `/t/p/w${w}/`)} ${w}w`).join(', ');
}
