import type {
  ListFilters,
  MovieSummary,
  PaginatedResponse,
  TraktListEntry,
  TraktListItemResponse,
  TraktListSummary,
} from '../types';
import { apiClient } from './apiClient';
import { isProfane, warmupProfanity } from './profanity';

const TRAKT_BASE_URL = 'https://api.trakt.tv';
const TRAKT_CLIENT_ID = import.meta.env.VITE_TRAKT_CLIENT_ID || '';

function traktHeaders(): Record<string, string> {
  if (!TRAKT_CLIENT_ID) throw new Error('VITE_TRAKT_CLIENT_ID is not configured.');
  return {
    'trakt-api-version': '2',
    'trakt-api-key': TRAKT_CLIENT_ID,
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

export const traktClient = {
  async getPopularLists(page = 1): Promise<PaginatedResponse<TraktListSummary>> {
    const [, res] = await Promise.all([
      warmupProfanity(),
      fetch(`${TRAKT_BASE_URL}/lists/popular?page=${page}&limit=100`, {
        headers: traktHeaders(),
      }),
    ]);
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
  },

  async searchLists(query: string, page = 1): Promise<PaginatedResponse<TraktListSummary>> {
    await warmupProfanity();
    const clean = query.trim();
    if (!clean || isProfane(clean)) {
      return { items: [], page, total_pages: 0, total_items: 0, has_more: false, next_page: null };
    }
    const res = await fetch(`${TRAKT_BASE_URL}/search/list?query=${encodeURIComponent(clean)}&page=${page}&limit=100`, {
      headers: traktHeaders(),
    });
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
  },

  async getListItems(listId: number, page = 1, filters: ListFilters = {}): Promise<PaginatedResponse<MovieSummary>> {
    let subpath = '/items/movie,show,season,episode';
    if (filters.media_type === 'movie') subpath = '/items/movies';
    else if (filters.media_type === 'tv') subpath = '/items/show,season,episode';

    const params = new URLSearchParams({ page: String(page), limit: '100' });
    if (filters.sort_by) params.set('sort_by', filters.sort_by);
    if (filters.sort_order) params.set('sort_how', filters.sort_order);

    const res = await fetch(`${TRAKT_BASE_URL}/lists/${listId}${subpath}?${params.toString()}`, {
      headers: traktHeaders(),
    });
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
