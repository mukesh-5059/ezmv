import type { MediaType, MovieSummary } from '../types/api';

const PREFIX = 'ezmv_summary_v1:';

export function cacheMovieSummary(movie: MovieSummary): void {
  try {
    if (movie.tmdb_id && movie.tmdb_id > 0) {
      sessionStorage.setItem(`${PREFIX}${movie.media_type}:${movie.tmdb_id}`, JSON.stringify(movie));
    }
    if (movie.imdb_id) {
      sessionStorage.setItem(`${PREFIX}${movie.media_type}:${movie.imdb_id}`, JSON.stringify(movie));
    }
  } catch {
    // Ignore storage quota errors
  }
}

export function getCachedMovieSummary(mediaType: MediaType, idOrTmdb: string | number): MovieSummary | null {
  try {
    const raw = sessionStorage.getItem(`${PREFIX}${mediaType}:${idOrTmdb}`);
    if (!raw) return null;
    return JSON.parse(raw) as MovieSummary;
  } catch {
    return null;
  }
}
