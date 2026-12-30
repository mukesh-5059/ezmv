import type {
  ListFilters,
  MovieSummary,
  PaginatedResponse,
  TraktListEntry,
  TraktListItemResponse,
  TraktListSummary,
  TraktPersonDetails,
  TraktPersonPayload,
  TraktPersonSearchItem,
} from '../types';
import { apiClient } from './apiClient';
import { isProfane, warmupProfanity } from './profanity';

const TRAKT_BASE_URL = 'https://api.trakt.tv';
const TRAKT_CLIENT_ID = import.meta.env.VITE_TRAKT_CLIENT_ID || '';
const MAX_INLINE_RETRY_WAIT_MS = 5_000;
const MAX_RATE_LIMIT_RETRIES = 2;

const responseCache = new Map<string, { expiresAt: number; value: unknown }>();
const inFlightCache = new Map<string, Promise<unknown>>();
let rateLimitUntilMs = 0;

export class TraktRateLimitError extends Error {
  retryAfterSeconds: number;

  constructor(retryAfterSeconds: number) {
    const secs = Math.max(1, Math.ceil(retryAfterSeconds));
    super(`Trakt rate limit reached. Please try again in ${secs}s.`);
    this.name = 'TraktRateLimitError';
    this.retryAfterSeconds = secs;
  }
}

function traktHeaders(): Record<string, string> {
  if (!TRAKT_CLIENT_ID) throw new Error('VITE_TRAKT_CLIENT_ID is not configured.');
  return {
    'trakt-api-version': '2',
    'trakt-api-key': TRAKT_CLIENT_ID,
  };
}

function parseRetryDelayMs(res: Response): number | null {
  const retryAfter = res.headers.get('retry-after');
  if (retryAfter) {
    const secs = Number(retryAfter);
    if (!Number.isNaN(secs) && secs >= 0) return secs * 1000;
    const dateMs = Date.parse(retryAfter);
    if (!Number.isNaN(dateMs)) return Math.max(0, dateMs - Date.now());
  }

  const rateLimitHeader = res.headers.get('x-ratelimit');
  if (rateLimitHeader) {
    try {
      const parsed = JSON.parse(rateLimitHeader) as { until?: string };
      if (parsed.until) {
        const untilMs = Date.parse(parsed.until);
        if (!Number.isNaN(untilMs)) return Math.max(0, untilMs - Date.now());
      }
    } catch {
      return null;
    }
  }
  return null;
}

function updateCooldownFromHeaders(res: Response) {
  const header = res.headers.get('x-ratelimit');
  if (!header) return;
  try {
    const parsed = JSON.parse(header) as { remaining?: number; until?: string };
    if (parsed.remaining === 0 && parsed.until) {
      const untilMs = Date.parse(parsed.until);
      if (!Number.isNaN(untilMs) && untilMs > rateLimitUntilMs) rateLimitUntilMs = untilMs;
    }
  } catch {
    return;
  }
}

function sleepWithAbort(ms: number, signal?: AbortSignal): Promise<void> {
  if (signal?.aborted) return Promise.reject(new DOMException('Aborted', 'AbortError'));
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      signal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    const onAbort = () => {
      clearTimeout(timer);
      reject(new DOMException('Aborted', 'AbortError'));
    };
    signal?.addEventListener('abort', onAbort, { once: true });
  });
}

async function traktFetch(path: string, signal?: AbortSignal): Promise<Response> {
  const url = `${TRAKT_BASE_URL}${path}`;
  for (let attempt = 0; attempt <= MAX_RATE_LIMIT_RETRIES; attempt++) {
    const cooldownRemainingMs = rateLimitUntilMs - Date.now();
    if (cooldownRemainingMs > 0) {
      if (cooldownRemainingMs > MAX_INLINE_RETRY_WAIT_MS) {
        throw new TraktRateLimitError(cooldownRemainingMs / 1000);
      }
      await sleepWithAbort(cooldownRemainingMs + Math.floor(Math.random() * 200), signal);
    }

    const res = await fetch(url, { headers: traktHeaders(), signal });
    updateCooldownFromHeaders(res);
    if (res.status !== 429) return res;

    const retryHeader = res.headers.get('retry-after');
    const rateHeader = res.headers.get('x-ratelimit');
    console.warn('[Trakt 429]', {
      status: res.status,
      method: 'GET',
      endpoint: path,
      authenticated: false,
      retryAfter: retryHeader,
      xRatelimit: rateHeader,
    });

    const parsedWaitMs = parseRetryDelayMs(res);
    if (parsedWaitMs !== null && parsedWaitMs > 0) {
      rateLimitUntilMs = Math.max(rateLimitUntilMs, Date.now() + parsedWaitMs);
    }

    const waitMs =
      parsedWaitMs !== null
        ? parsedWaitMs + Math.floor(Math.random() * 250)
        : Math.min(MAX_INLINE_RETRY_WAIT_MS, 600 * 2 ** attempt) + Math.floor(Math.random() * 350);

    if (attempt >= MAX_RATE_LIMIT_RETRIES || waitMs > MAX_INLINE_RETRY_WAIT_MS) {
      throw new TraktRateLimitError(waitMs / 1000);
    }

    await sleepWithAbort(waitMs, signal);
  }
  throw new TraktRateLimitError(5);
}

function cachedTraktFetch<T>(key: string, ttlMs: number, loader: () => Promise<T>): Promise<T> {
  const hit = responseCache.get(key);
  if (hit && hit.expiresAt > Date.now()) return Promise.resolve(hit.value as T);
  const pending = inFlightCache.get(key);
  if (pending) return pending as Promise<T>;

  const req = loader()
    .then((value) => {
      responseCache.set(key, { expiresAt: Date.now() + ttlMs, value });
      inFlightCache.delete(key);
      return value;
    })
    .catch((err) => {
      inFlightCache.delete(key);
      throw err;
    });
  inFlightCache.set(key, req);
  return req;
}

function normalizeTraktImageUrl(raw?: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) return trimmed;
  if (trimmed.startsWith('//')) return `https:${trimmed}`;
  return `https://${trimmed}`;
}

function parseTraktPerson(raw: TraktPersonPayload | null | undefined): TraktPersonDetails | null {
  if (!raw || typeof raw !== 'object') return null;
  const tmdbId = Number(raw.ids?.tmdb || 0);
  const traktId = Number(raw.ids?.trakt || 0);
  const name = String(raw.name ?? '').trim();
  if (!tmdbId || !name) return null;

  return {
    traktId,
    tmdbId,
    imdbId: raw.ids?.imdb || undefined,
    slug: String(raw.ids?.slug || traktId || tmdbId),
    name,
    biography: String(raw.biography ?? '').trim(),
    summary: String(raw.summary ?? '').trim(),
    birthday: raw.birthday || null,
    death: raw.death || null,
    birthplace: raw.birthplace || null,
    knownForDepartment: raw.known_for_department || null,
    headshot: normalizeTraktImageUrl(raw.images?.headshot?.[0]),
    fanart: normalizeTraktImageUrl(raw.images?.fanart?.[0]),
    homepage: raw.homepage || null,
    socialIds: raw.social_ids || null,
  };
}

function parseTraktListSummary(raw: TraktListItemResponse | null | undefined): TraktListSummary | null {
  if (!raw || typeof raw !== 'object') return null;
  const listObj = raw.list && typeof raw.list === 'object' ? raw.list : raw;
  const idsObj = listObj.ids || {};
  const id = Number(idsObj.trakt ?? listObj.id ?? raw.id ?? 0);
  const name = String(listObj.name ?? raw.name ?? '').trim();
  if (!id || !name) return null;

  const userObj = listObj.user;
  const userName =
    userObj && typeof userObj === 'object'
      ? String(userObj.username ?? '')
      : String(listObj.user_name ?? listObj.username ?? raw.user_name ?? '');

  return {
    id,
    name,
    description: String(listObj.description ?? raw.description ?? ''),
    user_name: userName,
    slug: String(idsObj.slug ?? listObj.slug ?? raw.slug ?? ''),
    item_count: Number(listObj.item_count ?? listObj.itemCount ?? raw.item_count ?? 0),
    likes: Number(raw.like_count ?? raw.likes ?? listObj.likes ?? listObj.like_count ?? 0),
    sort_by: listObj.sort_by,
    sort_how: listObj.sort_how,
  };
}

function parsePagination(res: Response, page: number, count: number) {
  const headerPage = Number(res.headers.get('x-pagination-page') || '') || page;
  const totalPages = Number(res.headers.get('x-pagination-page-count') || '') || (count >= 100 ? headerPage + 1 : headerPage);
  const totalItems = Number(res.headers.get('x-pagination-item-count') || '') || count;
  const hasMore = headerPage < totalPages;
  return { page: headerPage, totalPages, totalItems, hasMore, nextPage: hasMore ? headerPage + 1 : null };
}

function filterListMovies(movies: MovieSummary[], filters: ListFilters): MovieSummary[] {
  let out = movies;
  if (filters.media_type && filters.media_type !== 'all') {
    out = out.filter((m) => m.media_type === filters.media_type);
  }
  if (filters.genre) {
    const gTarget = filters.genre.toLowerCase();
    out = out.filter((m) => m.genres.some((g) => g.slug.toLowerCase() === gTarget || g.name.toLowerCase() === gTarget));
  }
  if (filters.min_rating && filters.min_rating > 0) {
    out = out.filter((m) => m.rating_score >= filters.min_rating!);
  }
  if (filters.year) {
    out = out.filter((m) => {
      const y = Number(m.release_date?.slice(0, 4));
      if (!y) return false;
      if (filters.year === 2020) return y >= 2020 && y <= 2029;
      if (filters.year === 2010) return y >= 2010 && y <= 2019;
      if (filters.year === 2000) return y >= 2000 && y <= 2009;
      if (filters.year === 1990) return y >= 1990 && y <= 1999;
      if (filters.year === 1980) return y < 1990;
      return y === filters.year;
    });
  }
  return out;
}

function isSafeList(list: TraktListSummary): boolean {
  return !isProfane(list.name) && !isProfane(list.description) && !isProfane(list.slug);
}

function isSafePerson(person: TraktPersonDetails): boolean {
  return !isProfane(person.name) && !isProfane(person.summary) && !isProfane(person.biography);
}

export const traktClient = {
  async getPopularLists(page = 1): Promise<PaginatedResponse<TraktListSummary>> {
    return cachedTraktFetch(`trakt:lists:popular:${page}`, 5 * 60_000, async () => {
      const [, res] = await Promise.all([warmupProfanity(), traktFetch(`/lists/popular?page=${page}&limit=100`)]);
      if (!res.ok) throw new Error(`Trakt popular lists failed (${res.status})`);
      const raw = (await res.json()) as TraktListItemResponse[];
      const items = raw
        .map(parseTraktListSummary)
        .filter((x): x is TraktListSummary => x !== null && isSafeList(x));
      const pg = parsePagination(res, page, raw.length);
      return {
        items,
        page: pg.page,
        total_pages: pg.totalPages,
        total_items: pg.totalItems,
        has_more: pg.hasMore,
        next_page: pg.nextPage,
      };
    });
  },

  async searchLists(query: string, page = 1): Promise<PaginatedResponse<TraktListSummary>> {
    await warmupProfanity();
    const clean = query.trim();
    if (!clean || isProfane(clean)) {
      return { items: [], page, total_pages: 0, total_items: 0, has_more: false, next_page: null };
    }
    return cachedTraktFetch(`trakt:lists:search:${clean.toLowerCase()}:${page}`, 5 * 60_000, async () => {
      const res = await traktFetch(`/search/list?query=${encodeURIComponent(clean)}&page=${page}&limit=100`);
      if (!res.ok) throw new Error(`Trakt search lists failed (${res.status})`);
      const raw = (await res.json()) as TraktListItemResponse[];
      const items = raw
        .map(parseTraktListSummary)
        .filter((x): x is TraktListSummary => x !== null && isSafeList(x))
        .sort((a, b) => b.likes - a.likes);
      const pg = parsePagination(res, page, raw.length);
      return {
        items,
        page: pg.page,
        total_pages: pg.totalPages,
        total_items: pg.totalItems,
        has_more: pg.hasMore,
        next_page: pg.nextPage,
      };
    });
  },

  async searchPeople(
    query: string,
    page = 1,
    signal?: AbortSignal,
  ): Promise<PaginatedResponse<TraktPersonDetails>> {
    await warmupProfanity();
    const clean = query.trim();
    if (!clean || isProfane(clean)) {
      return { items: [], page, total_pages: 0, total_items: 0, has_more: false, next_page: null };
    }
    const cacheKey = `trakt:people:search:${clean.toLowerCase()}:${page}`;
    const hit = responseCache.get(cacheKey);
    if (hit && hit.expiresAt > Date.now()) return hit.value as PaginatedResponse<TraktPersonDetails>;

    const res = await traktFetch(
      `/search/person?query=${encodeURIComponent(clean)}&page=${page}&limit=24&extended=full`,
      signal,
    );
    if (!res.ok) throw new Error(`Trakt person search failed (${res.status})`);
    const raw = (await res.json()) as TraktPersonSearchItem[];
    const seen = new Set<number>();
    const items: TraktPersonDetails[] = [];
    for (const entry of raw) {
      const parsed = parseTraktPerson(entry?.person);
      if (!parsed || !isSafePerson(parsed) || seen.has(parsed.tmdbId)) continue;
      seen.add(parsed.tmdbId);
      items.push(parsed);
    }
    const pg = parsePagination(res, page, raw.length);
    const result: PaginatedResponse<TraktPersonDetails> = {
      items,
      page: pg.page,
      total_pages: pg.totalPages,
      total_items: pg.totalItems,
      has_more: pg.hasMore,
      next_page: pg.nextPage,
    };
    responseCache.set(cacheKey, { expiresAt: Date.now() + 5 * 60_000, value: result });
    return result;
  },

  async lookupPersonByTmdb(tmdbId: number, signal?: AbortSignal): Promise<TraktPersonDetails | null> {
    if (!tmdbId || Number.isNaN(tmdbId)) return null;
    const cacheKey = `trakt:person:tmdb:${tmdbId}`;
    const hit = responseCache.get(cacheKey);
    if (hit && hit.expiresAt > Date.now()) return hit.value as TraktPersonDetails | null;

    const res = await traktFetch(`/search/tmdb/${tmdbId}?type=person&extended=full`, signal);
    if (!res.ok) return null;
    const raw = (await res.json()) as TraktPersonSearchItem[];
    const parsed = parseTraktPerson(raw?.[0]?.person);
    if (!parsed) return null;
    await warmupProfanity();
    if (!isSafePerson(parsed)) return null;
    responseCache.set(cacheKey, { expiresAt: Date.now() + 15 * 60_000, value: parsed });
    return parsed;
  },

  async getPersonLists(
    idOrSlug: string | number,
    page = 1,
    signal?: AbortSignal,
  ): Promise<PaginatedResponse<TraktListSummary>> {
    const cacheKey = `trakt:person:lists:${idOrSlug}:${page}`;
    const hit = responseCache.get(cacheKey);
    if (hit && hit.expiresAt > Date.now()) return hit.value as PaginatedResponse<TraktListSummary>;

    const [, res] = await Promise.all([
      warmupProfanity(),
      traktFetch(`/people/${encodeURIComponent(String(idOrSlug))}/lists/all/popular?page=${page}&limit=12`, signal),
    ]);
    if (!res.ok) throw new Error(`Trakt person lists failed (${res.status})`);
    const raw = (await res.json()) as TraktListItemResponse[];
    const items = raw
      .map(parseTraktListSummary)
      .filter((x): x is TraktListSummary => x !== null && isSafeList(x));
    const pg = parsePagination(res, page, raw.length);
    const result: PaginatedResponse<TraktListSummary> = {
      items,
      page: pg.page,
      total_pages: pg.totalPages,
      total_items: pg.totalItems,
      has_more: pg.hasMore,
      next_page: pg.nextPage,
    };
    responseCache.set(cacheKey, { expiresAt: Date.now() + 10 * 60_000, value: result });
    return result;
  },

  async getListItems(listId: number, page = 1, filters: ListFilters = {}): Promise<PaginatedResponse<MovieSummary>> {
    let subpath = '/items/movie,show,season,episode';
    if (filters.media_type === 'movie') subpath = '/items/movies';
    else if (filters.media_type === 'tv') subpath = '/items/show,season,episode';

    const params = new URLSearchParams({ page: String(page), limit: '100' });
    if (filters.sort_by) params.set('sort_by', filters.sort_by);
    if (filters.sort_order) params.set('sort_how', filters.sort_order);

    const res = await traktFetch(`/lists/${listId}${subpath}?${params.toString()}`);
    if (!res.ok) throw new Error(`Trakt list items failed (${res.status})`);

    const raw = (await res.json()) as TraktListEntry[];
    interface ParsedTraktEntry {
      imdbId: string;
      entryId?: number;
      traktType: 'movie' | 'show' | 'season' | 'episode';
      seasonNumber?: number;
      episodeNumber?: number;
      episodeTitle?: string;
    }

    const entries: ParsedTraktEntry[] = [];
    const uniqueImdbIds: string[] = [];
    const seenImdb = new Set<string>();

    for (let i = 0; i < raw.length; i++) {
      const item = raw[i];
      if (!item || typeof item !== 'object') continue;
      if (item.type === 'person' || (item.person && !item.movie && !item.show)) continue;

      let traktType: ParsedTraktEntry['traktType'] | null = null;
      let imdb: string | undefined;
      let seasonNumber: number | undefined;
      let episodeNumber: number | undefined;
      let episodeTitle: string | undefined;

      if (item.type === 'episode' || item.episode) {
        traktType = 'episode';
        imdb = item.show?.ids?.imdb;
        if (typeof item.episode?.season === 'number') seasonNumber = item.episode.season;
        if (typeof item.episode?.number === 'number') episodeNumber = item.episode.number;
        if (item.episode?.title) episodeTitle = item.episode.title;
      } else if (item.type === 'season' || item.season) {
        traktType = 'season';
        imdb = item.show?.ids?.imdb;
        if (typeof item.season?.number === 'number') seasonNumber = item.season.number;
      } else if (item.type === 'show' || item.show) {
        traktType = 'show';
        imdb = item.show?.ids?.imdb;
      } else if (item.type === 'movie' || item.movie) {
        traktType = 'movie';
        imdb = item.movie?.ids?.imdb;
      }

      if (!traktType || typeof imdb !== 'string' || !imdb.startsWith('tt')) continue;
      entries.push({
        imdbId: imdb,
        entryId: typeof item.id === 'number' ? item.id : undefined,
        traktType,
        seasonNumber,
        episodeNumber,
        episodeTitle,
      });
      if (!seenImdb.has(imdb)) {
        seenImdb.add(imdb);
        uniqueImdbIds.push(imdb);
      }
    }

    const pg = parsePagination(res, page, raw.length);
    if (!uniqueImdbIds.length) {
      return { items: [], page: pg.page, total_pages: pg.totalPages, total_items: pg.totalItems, has_more: pg.hasMore, next_page: pg.nextPage };
    }

    const resolved = await apiClient.resolveMovies(uniqueImdbIds, {
      mediaType: filters.media_type,
      minRating: filters.min_rating,
    });
    await warmupProfanity();
    const resolvedByImdb = new Map<string, MovieSummary>();
    for (const m of resolved) {
      if (!m.imdb_id || isProfane(m.title) || isProfane(m.overview)) continue;
      resolvedByImdb.set(m.imdb_id, m);
    }

    const hydrated: MovieSummary[] = [];
    for (const entry of entries) {
      const base = resolvedByImdb.get(entry.imdbId);
      if (!base) continue;
      hydrated.push({
        ...base,
        list_entry_id: entry.entryId,
        trakt_type: entry.traktType,
        season_number: entry.seasonNumber,
        episode_number: entry.episodeNumber,
        episode_title: entry.episodeTitle,
      });
    }

    const filtered = filterListMovies(hydrated, filters);
    return {
      items: filtered,
      page: pg.page,
      total_pages: pg.totalPages,
      total_items: pg.totalItems,
      has_more: pg.hasMore,
      next_page: pg.nextPage,
    };
  },
};
