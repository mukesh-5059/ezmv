import { openDB, type DBSchema, type IDBPDatabase } from 'idb';
import { isProfane } from './profanity';
import type {
  ContinueWatchingEntry,
  EpisodeProgressRecord,
  MediaLibraryItem,
  MediaType,
  MovieSummary,
  TraktListSummary,
  TvSeasonResponse,
  TvSeasonSummary,
  WatchlistEntry,
} from '../types/api';

interface EzMvDbSchema extends DBSchema {
  media_items: {
    key: string;
    value: MediaLibraryItem;
    indexes: { 'by-updated': number; 'by-state': string };
  };
  episode_progress: {
    key: string;
    value: EpisodeProgressRecord;
    indexes: { 'by-media': string };
  };
  watchlist: {
    key: string;
    value: WatchlistEntry;
    indexes: { 'by-added': number };
  };
  starred_lists: {
    key: number;
    value: TraktListSummary & { starredAt: number };
  };
  favorite_actors: {
    key: number;
    value: { tmdbId: number; name?: string; profilePath?: string | null; addedAt: number };
  };
}

const DB_NAME = 'ezmv-library';
const DB_VERSION = 1;
const SEARCH_HISTORY_KEY = 'ezmv_search_history_v1';

let dbPromise: Promise<IDBPDatabase<EzMvDbSchema>> | null = null;

function getDb() {
  if (!dbPromise) {
    dbPromise = openDB<EzMvDbSchema>(DB_NAME, DB_VERSION, {
      upgrade(db) {
        if (!db.objectStoreNames.contains('media_items')) {
          const store = db.createObjectStore('media_items', { keyPath: 'mediaKey' });
          store.createIndex('by-updated', 'updatedAt');
          store.createIndex('by-state', 'libraryState');
        }
        if (!db.objectStoreNames.contains('episode_progress')) {
          const ep = db.createObjectStore('episode_progress', { keyPath: 'key' });
          ep.createIndex('by-media', 'mediaKey');
        }
        if (!db.objectStoreNames.contains('watchlist')) {
          const wl = db.createObjectStore('watchlist', { keyPath: 'mediaKey' });
          wl.createIndex('by-added', 'addedAt');
        }
        if (!db.objectStoreNames.contains('starred_lists')) {
          db.createObjectStore('starred_lists', { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains('favorite_actors')) {
          db.createObjectStore('favorite_actors', { keyPath: 'tmdbId' });
        }
      },
    });
  }
  return dbPromise;
}

export function buildMediaKey(mediaType: MediaType, imdbId: string, tmdbId?: number | null): string {
  if (tmdbId && tmdbId > 0) return `${mediaType}:tmdb:${tmdbId}`;
  return `${mediaType}:imdb:${imdbId}`;
}

async function findMediaRow(
  db: IDBPDatabase<EzMvDbSchema>,
  imdbId: string,
  tmdbId?: number | null,
  mediaType?: MediaType,
): Promise<MediaLibraryItem | undefined> {
  if (mediaType && tmdbId && tmdbId > 0) {
    const direct = await db.get('media_items', `${mediaType}:tmdb:${tmdbId}`);
    if (direct) return direct;
  }
  if (mediaType && imdbId) {
    const byImdb = await db.get('media_items', `${mediaType}:imdb:${imdbId}`);
    if (byImdb) return byImdb;
  }
  const all = await db.getAll('media_items');
  return all.find(
    (item) =>
      (!mediaType || item.mediaType === mediaType) &&
      ((tmdbId && tmdbId > 0 && item.tmdbId === tmdbId) || (imdbId && item.imdbId === imdbId)),
  );
}

function findNextReleasedEpisode(params: {
  seasons: TvSeasonSummary[];
  releasedMap: Record<number, number[]>;
  completedKeys: Set<string>;
  afterSeason?: number | null;
  afterEpisode?: number | null;
}): { season: number; episode: number } | null {
  const regular = params.seasons
    .filter((s) => s.season_number > 0 && s.episode_count > 0)
    .sort((a, b) => a.season_number - b.season_number);

  for (const s of regular) {
    const eps = params.releasedMap[s.season_number]
      ? [...params.releasedMap[s.season_number]].sort((a, b) => a - b)
      : Array.from({ length: s.episode_count }, (_, i) => i + 1);

    for (const epNum of eps) {
      if (params.afterSeason != null && params.afterEpisode != null) {
        if (s.season_number < params.afterSeason) continue;
        if (s.season_number === params.afterSeason && epNum <= params.afterEpisode) continue;
      }
      if (!params.completedKeys.has(`${s.season_number}:${epNum}`)) {
        return { season: s.season_number, episode: epNum };
      }
    }
  }
  return null;
}

async function recomputeSeriesState(
  db: IDBPDatabase<EzMvDbSchema>,
  mediaKey: string,
  preferred?: { season: number; episode: number },
) {
  const item = await db.get('media_items', mediaKey);
  if (!item) return;

  const epRows = await db.getAllFromIndex('episode_progress', 'by-media', mediaKey);
  const completedKeys = new Set(epRows.filter((r) => r.isCompleted).map((r) => `${r.season}:${r.episode}`));
  const inProgress = epRows
    .filter((r) => !r.isCompleted && r.positionMs >= 10000)
    .sort((a, b) => b.updatedAt - a.updatedAt);

  const completedSorted = epRows
    .filter((r) => r.isCompleted)
    .sort((a, b) => (b.season !== a.season ? b.season - a.season : b.episode - a.episode));

  const lastS = completedSorted[0]?.season ?? null;
  const lastE = completedSorted[0]?.episode ?? null;

  let nextState = item.libraryState;
  let activeSeason: number | null = null;
  let activeEpisode: number | null = null;
  let activePositionMs = 0;
  let activeDurationMs = 0;

  if (completedKeys.size === 0 && inProgress.length === 0) {
    nextState = 'none';
  } else if (preferred) {
    nextState = 'watching';
    activeSeason = preferred.season;
    activeEpisode = preferred.episode;
  } else if (inProgress.length > 0) {
    nextState = 'watching';
    activeSeason = inProgress[0].season;
    activeEpisode = inProgress[0].episode;
    activePositionMs = inProgress[0].positionMs;
    activeDurationMs = inProgress[0].durationMs;
  } else {
    const nextEp =
      findNextReleasedEpisode({
        seasons: item.seasons,
        releasedMap: item.releasedEpisodes,
        completedKeys,
        afterSeason: lastS,
        afterEpisode: lastE,
      }) ||
      findNextReleasedEpisode({
        seasons: item.seasons,
        releasedMap: item.releasedEpisodes,
        completedKeys,
      });

    if (nextEp) {
      nextState = 'watching';
      activeSeason = nextEp.season;
      activeEpisode = nextEp.episode;
    } else {
      nextState = item.isOngoing ? 'caught_up' : 'completed';
    }
  }

  await db.put('media_items', {
    ...item,
    libraryState: nextState,
    activeSeason,
    activeEpisode,
    activePositionMs,
    activeDurationMs,
    lastWatchedSeason: lastS,
    lastWatchedEpisode: lastE,
    updatedAt: Date.now(),
  });
}

export const storage = {
  async saveContinueWatching(entry: Omit<ContinueWatchingEntry, 'mediaKey'>): Promise<void> {
    const db = await getDb();
    const existing = await findMediaRow(db, entry.imdbId, entry.tmdbId, entry.mediaType);
    const key = existing?.mediaKey || buildMediaKey(entry.mediaType, entry.imdbId, entry.tmdbId);
    const now = Date.now();

    const base: MediaLibraryItem = {
      mediaKey: key,
      imdbId: entry.imdbId || existing?.imdbId || '',
      tmdbId: entry.tmdbId ?? existing?.tmdbId ?? null,
      mediaType: entry.mediaType,
      title: entry.title || existing?.title || '',
      posterPath: entry.posterPath || existing?.posterPath || '',
      backdropPath: entry.backdropPath || existing?.backdropPath || '',
      overview: entry.overview || existing?.overview || '',
      releaseDate: entry.releaseDate || existing?.releaseDate || '',
      ratingScore: entry.ratingScore ?? existing?.ratingScore ?? 0,
      voteCount: entry.voteCount ?? existing?.voteCount ?? 0,
      genres: entry.genres?.length ? entry.genres : existing?.genres || [],
      originalLanguage: entry.originalLanguage || existing?.originalLanguage || '',
      seriesStatus: entry.seriesStatus ?? existing?.seriesStatus ?? null,
      isOngoing: entry.isOngoing ?? existing?.isOngoing ?? false,
      seasons: entry.seasons?.length ? entry.seasons : existing?.seasons || [],
      releasedEpisodes: existing?.releasedEpisodes || {},
      libraryState: 'watching',
      activeSeason: entry.mediaType === 'tv' ? entry.season ?? null : null,
      activeEpisode: entry.mediaType === 'tv' ? entry.episode ?? null : null,
      activePositionMs: entry.positionMs,
      activeDurationMs: entry.durationMs,
      lastWatchedSeason: existing?.lastWatchedSeason ?? null,
      lastWatchedEpisode: existing?.lastWatchedEpisode ?? null,
      updatedAt: now,
    };

    await db.put('media_items', base);

    if (entry.mediaType === 'tv' && entry.season && entry.episode) {
      await db.put('episode_progress', {
        key: `${key}:${entry.season}:${entry.episode}`,
        mediaKey: key,
        season: entry.season,
        episode: entry.episode,
        positionMs: entry.positionMs,
        durationMs: entry.durationMs,
        isCompleted: false,
        updatedAt: now,
      });
    }
  },

  async markCompleted(entry: Omit<ContinueWatchingEntry, 'mediaKey'>): Promise<void> {
    const db = await getDb();
    const existing = await findMediaRow(db, entry.imdbId, entry.tmdbId, entry.mediaType);
    const key = existing?.mediaKey || buildMediaKey(entry.mediaType, entry.imdbId, entry.tmdbId);
    const now = Date.now();

    const mergedSeasons = entry.seasons?.length ? entry.seasons : existing?.seasons || [];
    const base: MediaLibraryItem = {
      mediaKey: key,
      imdbId: entry.imdbId || existing?.imdbId || '',
      tmdbId: entry.tmdbId ?? existing?.tmdbId ?? null,
      mediaType: entry.mediaType,
      title: entry.title || existing?.title || '',
      posterPath: entry.posterPath || existing?.posterPath || '',
      backdropPath: entry.backdropPath || existing?.backdropPath || '',
      overview: entry.overview || existing?.overview || '',
      releaseDate: entry.releaseDate || existing?.releaseDate || '',
      ratingScore: entry.ratingScore ?? existing?.ratingScore ?? 0,
      voteCount: entry.voteCount ?? existing?.voteCount ?? 0,
      genres: entry.genres?.length ? entry.genres : existing?.genres || [],
      originalLanguage: entry.originalLanguage || existing?.originalLanguage || '',
      seriesStatus: entry.seriesStatus ?? existing?.seriesStatus ?? null,
      isOngoing: entry.isOngoing ?? existing?.isOngoing ?? false,
      seasons: mergedSeasons,
      releasedEpisodes: existing?.releasedEpisodes || {},
      libraryState: entry.mediaType === 'movie' ? 'completed' : 'watching',
      activeSeason: null,
      activeEpisode: null,
      activePositionMs: 0,
      activeDurationMs: 0,
      lastWatchedSeason: entry.mediaType === 'tv' ? entry.season ?? existing?.lastWatchedSeason ?? null : null,
      lastWatchedEpisode: entry.mediaType === 'tv' ? entry.episode ?? existing?.lastWatchedEpisode ?? null : null,
      updatedAt: now,
    };

    await db.put('media_items', base);

    if (entry.mediaType === 'tv' && entry.season && entry.episode) {
      await db.put('episode_progress', {
        key: `${key}:${entry.season}:${entry.episode}`,
        mediaKey: key,
        season: entry.season,
        episode: entry.episode,
        positionMs: entry.durationMs || 45 * 60000,
        durationMs: entry.durationMs || 45 * 60000,
        isCompleted: true,
        updatedAt: now,
      });
      await recomputeSeriesState(db, key);
    }
  },

  async syncSeriesMetadata(
    series: MovieSummary,
    opts?: { seasons?: TvSeasonSummary[]; seriesStatus?: string | null; isOngoing?: boolean; loadedSeason?: TvSeasonResponse },
  ): Promise<void> {
    if (series.media_type !== 'tv') return;
    const db = await getDb();
    const existing = await findMediaRow(db, series.imdb_id, series.tmdb_id, 'tv');
    if (!existing) return;

    const releasedEpisodes = { ...existing.releasedEpisodes };
    if (opts?.loadedSeason) {
      releasedEpisodes[opts.loadedSeason.season_number] = opts.loadedSeason.episodes
        .filter((e) => e.is_released)
        .map((e) => e.episode_number)
        .sort((a, b) => a - b);
    }

    await db.put('media_items', {
      ...existing,
      seasons: opts?.seasons?.length ? opts.seasons : existing.seasons,
      seriesStatus: opts?.seriesStatus ?? existing.seriesStatus,
      isOngoing: opts?.isOngoing ?? existing.isOngoing,
      releasedEpisodes,
    });
    await recomputeSeriesState(db, existing.mediaKey);
  },

  async setEpisodeWatched(
    series: MovieSummary,
    opts: {
      season: number;
      episode: number;
      watched: boolean;
      seasons?: TvSeasonSummary[];
      seriesStatus?: string | null;
      isOngoing?: boolean;
      durationMs?: number;
    },
  ): Promise<void> {
    if (opts.watched) {
      const dur = opts.durationMs || 45 * 60000;
      await this.markCompleted({
        imdbId: series.imdb_id,
        tmdbId: series.tmdb_id,
        title: series.title,
        posterPath: series.poster_path,
        backdropPath: series.backdrop_path,
        mediaType: 'tv',
        season: opts.season,
        episode: opts.episode,
        positionMs: dur,
        durationMs: dur,
        updatedAt: Date.now(),
        overview: series.overview,
        releaseDate: series.release_date,
        ratingScore: series.rating_score,
        voteCount: series.vote_count,
        genres: series.genres.map((g) => g.name),
        originalLanguage: series.original_language,
        seasons: opts.seasons,
        seriesStatus: opts.seriesStatus,
        isOngoing: opts.isOngoing,
      });
      return;
    }

    const db = await getDb();
    const existing = await findMediaRow(db, series.imdb_id, series.tmdb_id, 'tv');
    if (!existing) return;
    await db.delete('episode_progress', `${existing.mediaKey}:${opts.season}:${opts.episode}`);
    await recomputeSeriesState(db, existing.mediaKey, { season: opts.season, episode: opts.episode });
  },

  async setSeasonWatched(
    series: MovieSummary,
    opts: {
      season: TvSeasonResponse;
      watched: boolean;
      seasons?: TvSeasonSummary[];
      seriesStatus?: string | null;
      isOngoing?: boolean;
    },
  ): Promise<void> {
    const db = await getDb();
    const existing = await findMediaRow(db, series.imdb_id, series.tmdb_id, 'tv');
    if (!existing && !opts.watched) return;

    const key = existing?.mediaKey || buildMediaKey('tv', series.imdb_id, series.tmdb_id);
    const now = Date.now();
    const releasedMap = { ...(existing?.releasedEpisodes || {}) };
    const releasedEps = opts.season.episodes
      .filter((e) => e.is_released)
      .map((e) => e.episode_number)
      .sort((a, b) => a - b);
    releasedMap[opts.season.season_number] = releasedEps;

    const item: MediaLibraryItem = {
      mediaKey: key,
      imdbId: series.imdb_id || existing?.imdbId || '',
      tmdbId: series.tmdb_id ?? existing?.tmdbId ?? null,
      mediaType: 'tv',
      title: series.title || existing?.title || '',
      posterPath: series.poster_path || existing?.posterPath || '',
      backdropPath: series.backdrop_path || existing?.backdropPath || '',
      overview: series.overview || existing?.overview || '',
      releaseDate: series.release_date || existing?.releaseDate || '',
      ratingScore: series.rating_score || existing?.ratingScore || 0,
      voteCount: series.vote_count || existing?.voteCount || 0,
      genres: series.genres.length ? series.genres.map((g) => g.name) : existing?.genres || [],
      originalLanguage: series.original_language || existing?.originalLanguage || '',
      seriesStatus: opts.seriesStatus ?? existing?.seriesStatus ?? null,
      isOngoing: opts.isOngoing ?? existing?.isOngoing ?? false,
      seasons: opts.seasons?.length ? opts.seasons : existing?.seasons || [],
      releasedEpisodes: releasedMap,
      libraryState: existing?.libraryState || 'watching',
      activeSeason: existing?.activeSeason ?? null,
      activeEpisode: existing?.activeEpisode ?? null,
      activePositionMs: existing?.activePositionMs ?? 0,
      activeDurationMs: existing?.activeDurationMs ?? 0,
      lastWatchedSeason: existing?.lastWatchedSeason ?? null,
      lastWatchedEpisode: existing?.lastWatchedEpisode ?? null,
      updatedAt: now,
    };
    await db.put('media_items', item);

    if (opts.watched) {
      for (const ep of opts.season.episodes) {
        if (!ep.is_released) continue;
        const dur = (ep.runtime || 45) * 60000;
        await db.put('episode_progress', {
          key: `${key}:${opts.season.season_number}:${ep.episode_number}`,
          mediaKey: key,
          season: opts.season.season_number,
          episode: ep.episode_number,
          positionMs: dur,
          durationMs: dur,
          isCompleted: true,
          updatedAt: now,
        });
      }
      await recomputeSeriesState(db, key);
    } else {
      const epRows = await db.getAllFromIndex('episode_progress', 'by-media', key);
      for (const r of epRows) {
        if (r.season === opts.season.season_number) await db.delete('episode_progress', r.key);
      }
      const firstReleased = releasedEps[0];
      await recomputeSeriesState(
        db,
        key,
        firstReleased ? { season: opts.season.season_number, episode: firstReleased } : undefined,
      );
    }
  },

  async setMediaWatched(
    media: MovieSummary,
    opts: { watched: boolean; seasons?: TvSeasonSummary[]; seriesStatus?: string | null; isOngoing?: boolean },
  ): Promise<void> {
    const db = await getDb();
    const existing = await findMediaRow(db, media.imdb_id, media.tmdb_id, media.media_type);
    if (!opts.watched) {
      if (!existing) return;
      const eps = await db.getAllFromIndex('episode_progress', 'by-media', existing.mediaKey);
      for (const r of eps) await db.delete('episode_progress', r.key);
      await db.delete('media_items', existing.mediaKey);
      return;
    }

    if (media.media_type === 'movie') {
      const dur = (media.runtime || 90) * 60000;
      await this.markCompleted({
        imdbId: media.imdb_id,
        tmdbId: media.tmdb_id,
        title: media.title,
        posterPath: media.poster_path,
        backdropPath: media.backdrop_path,
        mediaType: 'movie',
        positionMs: dur,
        durationMs: dur,
        updatedAt: Date.now(),
        overview: media.overview,
        releaseDate: media.release_date,
        ratingScore: media.rating_score,
        voteCount: media.vote_count,
        genres: media.genres.map((g) => g.name),
        originalLanguage: media.original_language,
      });
      return;
    }

    const key = existing?.mediaKey || buildMediaKey('tv', media.imdb_id, media.tmdb_id);
    const now = Date.now();
    const effectiveSeasons = opts.seasons?.length ? opts.seasons : existing?.seasons || [];
    const releasedMap = existing?.releasedEpisodes || {};
    let lastS: number | null = null;
    let lastE: number | null = null;

    const regular = effectiveSeasons
      .filter((s) => s.season_number > 0 && s.episode_count > 0)
      .sort((a, b) => a.season_number - b.season_number);

    for (const s of regular) {
      const eps = releasedMap[s.season_number] || Array.from({ length: s.episode_count }, (_, i) => i + 1);
      for (const epNum of eps) {
        await db.put('episode_progress', {
          key: `${key}:${s.season_number}:${epNum}`,
          mediaKey: key,
          season: s.season_number,
          episode: epNum,
          positionMs: 45 * 60000,
          durationMs: 45 * 60000,
          isCompleted: true,
          updatedAt: now,
        });
        lastS = s.season_number;
        lastE = epNum;
      }
    }

    const isOngoing = opts.isOngoing ?? existing?.isOngoing ?? false;
    await db.put('media_items', {
      mediaKey: key,
      imdbId: media.imdb_id || existing?.imdbId || '',
      tmdbId: media.tmdb_id ?? existing?.tmdbId ?? null,
      mediaType: 'tv',
      title: media.title || existing?.title || '',
      posterPath: media.poster_path || existing?.posterPath || '',
      backdropPath: media.backdrop_path || existing?.backdropPath || '',
      overview: media.overview || existing?.overview || '',
      releaseDate: media.release_date || existing?.releaseDate || '',
      ratingScore: media.rating_score || existing?.ratingScore || 0,
      voteCount: media.vote_count || existing?.voteCount || 0,
      genres: media.genres.length ? media.genres.map((g) => g.name) : existing?.genres || [],
      originalLanguage: media.original_language || existing?.originalLanguage || '',
      seriesStatus: opts.seriesStatus ?? existing?.seriesStatus ?? null,
      isOngoing,
      seasons: effectiveSeasons,
      releasedEpisodes: releasedMap,
      libraryState: isOngoing ? 'caught_up' : 'completed',
      activeSeason: null,
      activeEpisode: null,
      activePositionMs: 0,
      activeDurationMs: 0,
      lastWatchedSeason: lastS,
      lastWatchedEpisode: lastE,
      updatedAt: now,
    });
  },

  async removeFromHistory(mediaKey: string): Promise<void> {
    const db = await getDb();
    const eps = await db.getAllFromIndex('episode_progress', 'by-media', mediaKey);
    for (const r of eps) await db.delete('episode_progress', r.key);
    await db.delete('media_items', mediaKey);
  },

  async getContinueWatching(): Promise<MediaLibraryItem[]> {
    const db = await getDb();
    const items = await db.getAllFromIndex('media_items', 'by-state', 'watching');
    return items.sort((a, b) => b.updatedAt - a.updatedAt);
  },

  async getLibraryHistory(): Promise<MediaLibraryItem[]> {
    const db = await getDb();
    const items = await db.getAll('media_items');
    return items.filter((i) => i.libraryState !== 'none').sort((a, b) => b.updatedAt - a.updatedAt);
  },

  async getLibraryItem(imdbId: string, tmdbId?: number | null, mediaType?: MediaType): Promise<MediaLibraryItem | undefined> {
    const db = await getDb();
    return findMediaRow(db, imdbId, tmdbId, mediaType);
  },

  async getShowEpisodeProgressMap(imdbId: string, tmdbId?: number | null): Promise<Record<string, EpisodeProgressRecord>> {
    const db = await getDb();
    const row = await findMediaRow(db, imdbId, tmdbId, 'tv');
    if (!row) return {};
    const eps = await db.getAllFromIndex('episode_progress', 'by-media', row.mediaKey);
    const out: Record<string, EpisodeProgressRecord> = {};
    for (const ep of eps) out[`${ep.season}:${ep.episode}`] = ep;
    return out;
  },

  async getEpisodeProgress(
    imdbId: string,
    season: number,
    episode: number,
    tmdbId?: number | null,
  ): Promise<EpisodeProgressRecord | undefined> {
    const db = await getDb();
    const row = await findMediaRow(db, imdbId, tmdbId, 'tv');
    if (!row) return undefined;
    return db.get('episode_progress', `${row.mediaKey}:${season}:${episode}`);
  },

  async isWatchlisted(imdbId: string, tmdbId?: number | null, mediaType?: MediaType): Promise<boolean> {
    const db = await getDb();
    if (mediaType && tmdbId) {
      if (await db.get('watchlist', `${mediaType}:tmdb:${tmdbId}`)) return true;
    }
    const all = await db.getAll('watchlist');
    return all.some((w) => (tmdbId && w.tmdbId === tmdbId) || (imdbId && w.imdbId === imdbId));
  },

  async toggleWatchlist(movie: MovieSummary): Promise<boolean> {
    const db = await getDb();
    const all = await db.getAll('watchlist');
    const existing = all.find(
      (w) =>
        w.mediaType === movie.media_type &&
        ((movie.tmdb_id && w.tmdbId === movie.tmdb_id) || (movie.imdb_id && w.imdbId === movie.imdb_id)),
    );
    if (existing) {
      await db.delete('watchlist', existing.mediaKey);
      return false;
    }
    const key = buildMediaKey(movie.media_type, movie.imdb_id, movie.tmdb_id);
    await db.put('watchlist', {
      mediaKey: key,
      imdbId: movie.imdb_id,
      tmdbId: movie.tmdb_id,
      mediaType: movie.media_type,
      title: movie.title,
      posterPath: movie.poster_path,
      backdropPath: movie.backdrop_path,
      overview: movie.overview,
      releaseDate: movie.release_date,
      ratingScore: movie.rating_score,
      voteCount: movie.vote_count,
      genres: movie.genres.map((g) => g.name),
      originalLanguage: movie.original_language,
      addedAt: Date.now(),
    });
    return true;
  },

  async getWatchlist(): Promise<WatchlistEntry[]> {
    const db = await getDb();
    const items = await db.getAllFromIndex('watchlist', 'by-added');
    return items.reverse();
  },

  async isListStarred(listId: number): Promise<boolean> {
    const db = await getDb();
    return Boolean(await db.get('starred_lists', listId));
  },

  async toggleStarredList(list: TraktListSummary): Promise<boolean> {
    const db = await getDb();
    const existing = await db.get('starred_lists', list.id);
    if (existing) {
      await db.delete('starred_lists', list.id);
      return false;
    }
    await db.put('starred_lists', { ...list, starredAt: Date.now() });
    return true;
  },

  async getStarredLists(): Promise<(TraktListSummary & { starredAt: number })[]> {
    const db = await getDb();
    const items = await db.getAll('starred_lists');
    return items.sort((a, b) => b.starredAt - a.starredAt);
  },

  async isActorFavorite(tmdbId: number): Promise<boolean> {
    const db = await getDb();
    return Boolean(await db.get('favorite_actors', tmdbId));
  },

  async toggleFavoriteActor(tmdbId: number, name?: string, profilePath?: string | null): Promise<boolean> {
    const db = await getDb();
    const existing = await db.get('favorite_actors', tmdbId);
    if (existing) {
      await db.delete('favorite_actors', tmdbId);
      return false;
    }
    await db.put('favorite_actors', { tmdbId, name, profilePath, addedAt: Date.now() });
    return true;
  },

  async getLibraryCounts(): Promise<{ watching: number; completed: number; watchlist: number }> {
    const db = await getDb();
    const items = await db.getAll('media_items');
    const watchlist = await db.count('watchlist');
    const watching = items.filter((i) => i.libraryState === 'watching').length;
    const completed = items.filter((i) => i.libraryState === 'completed' || i.libraryState === 'caught_up').length;
    return { watching, completed, watchlist };
  },

  getSearchHistory(): string[] {
    try {
      const raw = localStorage.getItem(SEARCH_HISTORY_KEY);
      if (!raw) return [];
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? parsed.filter((x): x is string => typeof x === 'string') : [];
    } catch {
      return [];
    }
  },

  addSearchHistory(query: string): string[] {
    const clean = query.trim();
    if (!clean || isProfane(clean)) return this.getSearchHistory();
    const next = [clean, ...this.getSearchHistory().filter((q) => q.toLowerCase() !== clean.toLowerCase())].slice(0, 12);
    localStorage.setItem(SEARCH_HISTORY_KEY, JSON.stringify(next));
    return next;
  },

  removeSearchHistoryItem(query: string): string[] {
    const next = this.getSearchHistory().filter((q) => q !== query);
    localStorage.setItem(SEARCH_HISTORY_KEY, JSON.stringify(next));
    return next;
  },

  clearSearchHistory(): void {
    localStorage.removeItem(SEARCH_HISTORY_KEY);
  },

  async clearAllHistory(): Promise<void> {
    const db = await getDb();
    await db.clear('media_items');
    await db.clear('episode_progress');
  },

  async exportLibraryJson(): Promise<string> {
    const db = await getDb();
    const payload = {
      version: 1,
      exportedAt: new Date().toISOString(),
      media_items: await db.getAll('media_items'),
      episode_progress: await db.getAll('episode_progress'),
      watchlist: await db.getAll('watchlist'),
      starred_lists: await db.getAll('starred_lists'),
      favorite_actors: await db.getAll('favorite_actors'),
    };
    return JSON.stringify(payload, null, 2);
  },

  async importLibraryJson(jsonText: string): Promise<void> {
    const parsed = JSON.parse(jsonText);
    if (!parsed || typeof parsed !== 'object') throw new Error('Invalid backup file');
    const db = await getDb();
    if (Array.isArray(parsed.media_items)) {
      for (const item of parsed.media_items) await db.put('media_items', item);
    }
    if (Array.isArray(parsed.episode_progress)) {
      for (const ep of parsed.episode_progress) await db.put('episode_progress', ep);
    }
    if (Array.isArray(parsed.watchlist)) {
      for (const wl of parsed.watchlist) await db.put('watchlist', wl);
    }
    if (Array.isArray(parsed.starred_lists)) {
      for (const sl of parsed.starred_lists) await db.put('starred_lists', sl);
    }
    if (Array.isArray(parsed.favorite_actors)) {
      for (const fa of parsed.favorite_actors) await db.put('favorite_actors', fa);
    }
  },
};

export function toMovieSummary(item: MediaLibraryItem | WatchlistEntry): MovieSummary {
  return {
    imdb_id: item.imdbId,
    tmdb_id: item.tmdbId,
    title: item.title,
    overview: item.overview,
    release_date: item.releaseDate,
    poster_path: item.posterPath,
    backdrop_path: item.backdropPath,
    rating_score: item.ratingScore,
    vote_count: item.voteCount,
    media_type: item.mediaType,
    genres: item.genres.map((name) => ({ slug: name.toLowerCase().replace(/\s+/g, '-'), name })),
    original_language: item.originalLanguage,
    runtime: 0,
  };
}
