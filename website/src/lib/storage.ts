import type { IDBPDatabase } from 'idb';
import { isProfane } from './profanity';
import {
  DB_VERSION,
  getDb,
  legacyRowToMovieSummary,
  migrateLibraryItem,
  migrateWatchlistEntry,
  type EzMvDbSchema,
} from './migrations';
import type {
  EpisodeProgressRecord,
  MediaLibraryItem,
  MediaType,
  MovieSummary,
  PlaybackProgressInput,
  TraktListSummary,
  TvSeasonResponse,
  TvSeasonSummary,
  WatchlistEntry,
} from '../types';

const SEARCH_HISTORY_KEY = 'ezmv_search_history_v1';
const libraryListeners = new Set<() => void>();

function emitLibraryChange(): void {
  for (const listener of libraryListeners) listener();
}

function mergeMovieSummary(incoming: MovieSummary, existing?: MovieSummary): MovieSummary {
  if (!existing) return incoming;
  return {
    imdb_id: incoming.imdb_id || existing.imdb_id,
    tmdb_id: incoming.tmdb_id ?? existing.tmdb_id,
    title: incoming.title || existing.title,
    overview: incoming.overview || existing.overview,
    release_date: incoming.release_date || existing.release_date,
    poster_path: incoming.poster_path || existing.poster_path,
    backdrop_path: incoming.backdrop_path || existing.backdrop_path,
    rating_score: incoming.rating_score || existing.rating_score,
    vote_count: incoming.vote_count || existing.vote_count,
    media_type: incoming.media_type,
    genres: incoming.genres.length ? incoming.genres : existing.genres,
    original_language: incoming.original_language || existing.original_language,
    runtime: incoming.runtime || existing.runtime,
  };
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
      (!mediaType || item.movie.media_type === mediaType) &&
      ((tmdbId && tmdbId > 0 && item.movie.tmdb_id === tmdbId) || (imdbId && item.movie.imdb_id === imdbId)),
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
  async ensureMediaItem(
    movie: MovieSummary,
    opts?: {
      season?: number;
      episode?: number;
      seasons?: TvSeasonSummary[];
      seriesStatus?: string | null;
      isOngoing?: boolean;
      lastEmbedProviderId?: string | null;
    },
  ): Promise<string> {
    const db = await getDb();
    const existing = await findMediaRow(db, movie.imdb_id, movie.tmdb_id, movie.media_type);
    const key = existing?.mediaKey || buildMediaKey(movie.media_type, movie.imdb_id, movie.tmdb_id);
    const now = Date.now();

    const item: MediaLibraryItem = {
      mediaKey: key,
      movie: mergeMovieSummary(movie, existing?.movie),
      seriesStatus: opts?.seriesStatus ?? existing?.seriesStatus ?? null,
      isOngoing: opts?.isOngoing ?? existing?.isOngoing ?? false,
      seasons: opts?.seasons?.length ? opts.seasons : existing?.seasons || [],
      releasedEpisodes: existing?.releasedEpisodes || {},
      libraryState: existing?.libraryState && existing.libraryState !== 'none' ? existing.libraryState : 'watching',
      activeSeason: movie.media_type === 'tv' ? opts?.season ?? existing?.activeSeason ?? null : null,
      activeEpisode: movie.media_type === 'tv' ? opts?.episode ?? existing?.activeEpisode ?? null : null,
      activePositionMs: existing?.activePositionMs ?? 0,
      activeDurationMs: existing?.activeDurationMs ?? 0,
      lastWatchedSeason: existing?.lastWatchedSeason ?? null,
      lastWatchedEpisode: existing?.lastWatchedEpisode ?? null,
      lastEmbedProviderId: opts?.lastEmbedProviderId ?? existing?.lastEmbedProviderId ?? null,
      updatedAt: now,
    };

    await db.put('media_items', item);
    if (!existing || existing.libraryState !== item.libraryState) emitLibraryChange();
    return key;
  },

  async saveLastEmbedProvider(
    movie: MovieSummary,
    providerId: string,
    opts?: {
      season?: number;
      episode?: number;
      seasons?: TvSeasonSummary[];
      seriesStatus?: string | null;
      isOngoing?: boolean;
    },
  ): Promise<void> {
    await this.ensureMediaItem(movie, { ...opts, lastEmbedProviderId: providerId });
  },

  async saveContinueWatching(update: PlaybackProgressInput): Promise<void> {
    const db = await getDb();
    const existing = await db.get('media_items', update.mediaKey);
    if (!existing) return;
    const now = Date.now();
    const isTv = existing.movie.media_type === 'tv';

    const tx = db.transaction(isTv && update.season && update.episode ? ['media_items', 'episode_progress'] : ['media_items'], 'readwrite');
    await tx.objectStore('media_items').put({
      ...existing,
      libraryState: 'watching',
      activeSeason: isTv ? update.season ?? null : null,
      activeEpisode: isTv ? update.episode ?? null : null,
      activePositionMs: update.positionMs,
      activeDurationMs: update.durationMs,
      updatedAt: now,
    });

    if (isTv && update.season && update.episode) {
      await tx.objectStore('episode_progress').put({
        key: `${existing.mediaKey}:${update.season}:${update.episode}`,
        mediaKey: existing.mediaKey,
        season: update.season,
        episode: update.episode,
        positionMs: update.positionMs,
        durationMs: update.durationMs,
        isCompleted: false,
        updatedAt: now,
      });
    }
    await tx.done;
    if (existing.libraryState !== 'watching') emitLibraryChange();
  },

  async markCompleted(update: PlaybackProgressInput): Promise<void> {
    const db = await getDb();
    const existing = await db.get('media_items', update.mediaKey);
    if (!existing) return;
    const now = Date.now();
    const isTv = existing.movie.media_type === 'tv';

    await db.put('media_items', {
      ...existing,
      libraryState: isTv ? 'watching' : 'completed',
      activeSeason: null,
      activeEpisode: null,
      activePositionMs: 0,
      activeDurationMs: 0,
      lastWatchedSeason: isTv ? update.season ?? existing.lastWatchedSeason : null,
      lastWatchedEpisode: isTv ? update.episode ?? existing.lastWatchedEpisode : null,
      updatedAt: now,
    });

    if (isTv && update.season && update.episode) {
      await db.put('episode_progress', {
        key: `${existing.mediaKey}:${update.season}:${update.episode}`,
        mediaKey: existing.mediaKey,
        season: update.season,
        episode: update.episode,
        positionMs: update.durationMs || 45 * 60000,
        durationMs: update.durationMs || 45 * 60000,
        isCompleted: true,
        updatedAt: now,
      });
      await recomputeSeriesState(db, existing.mediaKey);
    }
    emitLibraryChange();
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
      const mediaKey = await this.ensureMediaItem(series, {
        season: opts.season,
        episode: opts.episode,
        seasons: opts.seasons,
        seriesStatus: opts.seriesStatus,
        isOngoing: opts.isOngoing,
      });
      await this.markCompleted({
        mediaKey,
        season: opts.season,
        episode: opts.episode,
        positionMs: dur,
        durationMs: dur,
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
      movie: mergeMovieSummary(series, existing?.movie),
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
      const tx = db.transaction('episode_progress', 'readwrite');
      for (const ep of opts.season.episodes) {
        if (!ep.is_released) continue;
        const dur = (ep.runtime || 45) * 60000;
        tx.store.put({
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
      await tx.done;
      await recomputeSeriesState(db, key);
    } else {
      const epRows = await db.getAllFromIndex('episode_progress', 'by-media', key);
      const tx = db.transaction('episode_progress', 'readwrite');
      for (const r of epRows) {
        if (r.season === opts.season.season_number) tx.store.delete(r.key);
      }
      await tx.done;
      const firstReleased = releasedEps[0];
      await recomputeSeriesState(
        db,
        key,
        firstReleased ? { season: opts.season.season_number, episode: firstReleased } : undefined,
      );
    }
    emitLibraryChange();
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
      const tx = db.transaction(['media_items', 'episode_progress'], 'readwrite');
      for (const r of eps) tx.objectStore('episode_progress').delete(r.key);
      tx.objectStore('media_items').delete(existing.mediaKey);
      await tx.done;
      emitLibraryChange();
      return;
    }

    if (media.media_type === 'movie') {
      const dur = (media.runtime || 90) * 60000;
      const mediaKey = await this.ensureMediaItem(media);
      await this.markCompleted({
        mediaKey,
        positionMs: dur,
        durationMs: dur,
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

    const tx = db.transaction(['media_items', 'episode_progress'], 'readwrite');
    const epStore = tx.objectStore('episode_progress');
    for (const s of regular) {
      const eps = releasedMap[s.season_number] || Array.from({ length: s.episode_count }, (_, i) => i + 1);
      for (const epNum of eps) {
        epStore.put({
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
    tx.objectStore('media_items').put({
      mediaKey: key,
      movie: mergeMovieSummary(media, existing?.movie),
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
      lastEmbedProviderId: existing?.lastEmbedProviderId ?? null,
      updatedAt: now,
    });
    await tx.done;
    emitLibraryChange();
  },

  async removeFromHistory(mediaKey: string): Promise<void> {
    const db = await getDb();
    const eps = await db.getAllFromIndex('episode_progress', 'by-media', mediaKey);
    const tx = db.transaction(['media_items', 'episode_progress'], 'readwrite');
    for (const r of eps) tx.objectStore('episode_progress').delete(r.key);
    tx.objectStore('media_items').delete(mediaKey);
    await tx.done;
    emitLibraryChange();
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

  async getWatchedKeys(): Promise<Set<string>> {
    const db = await getDb();
    const [items, eps] = await Promise.all([db.getAll('media_items'), db.getAll('episode_progress')]);
    const completedByMedia = new Map<string, Map<number, Set<number>>>();

    for (const ep of eps) {
      if (!ep.isCompleted) continue;
      let bySeason = completedByMedia.get(ep.mediaKey);
      if (!bySeason) {
        bySeason = new Map();
        completedByMedia.set(ep.mediaKey, bySeason);
      }
      let epSet = bySeason.get(ep.season);
      if (!epSet) {
        epSet = new Set();
        bySeason.set(ep.season, epSet);
      }
      epSet.add(ep.episode);
    }

    const keys = new Set<string>();
    for (const item of items) {
      const ids = [
        item.movie.tmdb_id && item.movie.tmdb_id > 0 ? String(item.movie.tmdb_id) : '',
        item.movie.imdb_id,
      ].filter(Boolean);
      if (!ids.length) continue;

      const isWholeDone = item.libraryState === 'completed' || item.libraryState === 'caught_up';
      if (isWholeDone) {
        for (const id of ids) keys.add(`${item.movie.media_type}:${id}`);
      }
      if (item.movie.media_type !== 'tv') continue;

      const bySeason = completedByMedia.get(item.mediaKey);
      if (bySeason) {
        for (const [sNum, epSet] of bySeason) {
          for (const epNum of epSet) {
            for (const id of ids) keys.add(`tv:${id}:s${sNum}:e${epNum}`);
          }
        }
      }

      const seasonNums = new Set<number>();
      if (bySeason) {
        for (const sNum of bySeason.keys()) seasonNums.add(sNum);
      }
      for (const s of item.seasons) seasonNums.add(s.season_number);

      for (const sNum of seasonNums) {
        const epSet = bySeason?.get(sNum);
        const released = item.releasedEpisodes?.[sNum];
        const seasonMeta = item.seasons.find((s) => s.season_number === sNum);
        let seasonDone = false;
        if (released && released.length > 0) {
          seasonDone = Boolean(epSet && released.every((epNum) => epSet.has(epNum)));
        } else if (seasonMeta && seasonMeta.episode_count > 0) {
          seasonDone = Boolean(epSet && epSet.size >= seasonMeta.episode_count);
        } else if (isWholeDone && sNum > 0) {
          seasonDone = true;
        }
        if (seasonDone) {
          for (const id of ids) keys.add(`tv:${id}:s${sNum}`);
        }
      }
    }
    return keys;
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
    if (mediaType && tmdbId && tmdbId > 0 && (await db.get('watchlist', `${mediaType}:tmdb:${tmdbId}`))) return true;
    if (mediaType && imdbId && (await db.get('watchlist', `${mediaType}:imdb:${imdbId}`))) return true;
    if (!mediaType && tmdbId && tmdbId > 0) {
      if ((await db.get('watchlist', `movie:tmdb:${tmdbId}`)) || (await db.get('watchlist', `tv:tmdb:${tmdbId}`))) return true;
    }
    const all = await db.getAll('watchlist');
    return all.some((w) => (tmdbId && w.movie.tmdb_id === tmdbId) || (imdbId && w.movie.imdb_id === imdbId));
  },

  async toggleWatchlist(movie: MovieSummary): Promise<boolean> {
    const db = await getDb();
    const key = buildMediaKey(movie.media_type, movie.imdb_id, movie.tmdb_id);
    let existing = await db.get('watchlist', key);
    if (!existing && movie.imdb_id) {
      existing = await db.get('watchlist', `${movie.media_type}:imdb:${movie.imdb_id}`);
    }
    if (!existing) {
      const all = await db.getAll('watchlist');
      existing = all.find(
        (w) =>
          w.movie.media_type === movie.media_type &&
          ((movie.tmdb_id && w.movie.tmdb_id === movie.tmdb_id) || (movie.imdb_id && w.movie.imdb_id === movie.imdb_id)),
      );
    }
    if (existing) {
      await db.delete('watchlist', existing.mediaKey);
      emitLibraryChange();
      return false;
    }
    await db.put('watchlist', {
      mediaKey: key,
      movie,
      addedAt: Date.now(),
    });
    emitLibraryChange();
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

  async getFavoriteActors(): Promise<{ tmdbId: number; name?: string; profilePath?: string | null; addedAt: number }[]> {
    const db = await getDb();
    const items = await db.getAll('favorite_actors');
    return items.sort((a, b) => b.addedAt - a.addedAt);
  },

  subscribeLibraryChange(listener: () => void): () => void {
    libraryListeners.add(listener);
    return () => {
      libraryListeners.delete(listener);
    };
  },

  async getLibraryCounts(): Promise<{ watching: number; completed: number; watchlist: number }> {
    const db = await getDb();
    const [watching, completedExact, caughtUp, watchlist] = await Promise.all([
      db.countFromIndex('media_items', 'by-state', 'watching'),
      db.countFromIndex('media_items', 'by-state', 'completed'),
      db.countFromIndex('media_items', 'by-state', 'caught_up'),
      db.count('watchlist'),
    ]);
    return { watching, completed: completedExact + caughtUp, watchlist };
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
    const tx = db.transaction(['media_items', 'episode_progress'], 'readwrite');
    tx.objectStore('media_items').clear();
    tx.objectStore('episode_progress').clear();
    await tx.done;
    emitLibraryChange();
  },

  async exportLibraryJson(): Promise<string> {
    const db = await getDb();
    const payload = {
      version: DB_VERSION,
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
    const tx = db.transaction(
      ['media_items', 'episode_progress', 'watchlist', 'starred_lists', 'favorite_actors'],
      'readwrite',
    );
    if (Array.isArray(parsed.media_items)) {
      const store = tx.objectStore('media_items');
      for (const item of parsed.media_items) store.put(migrateLibraryItem(item));
    }
    if (Array.isArray(parsed.episode_progress)) {
      const store = tx.objectStore('episode_progress');
      for (const ep of parsed.episode_progress) store.put(ep);
    }
    if (Array.isArray(parsed.watchlist)) {
      const store = tx.objectStore('watchlist');
      for (const wl of parsed.watchlist) store.put(migrateWatchlistEntry(wl));
    }
    if (Array.isArray(parsed.starred_lists)) {
      const store = tx.objectStore('starred_lists');
      for (const sl of parsed.starred_lists) store.put(sl);
    }
    if (Array.isArray(parsed.favorite_actors)) {
      const store = tx.objectStore('favorite_actors');
      for (const fa of parsed.favorite_actors) store.put(fa);
    }
    await tx.done;
    emitLibraryChange();
  },
};

export function isMovieSummaryWatched(movie: MovieSummary, watchedKeys: Set<string>): boolean {
  const ids = [movie.tmdb_id && movie.tmdb_id > 0 ? String(movie.tmdb_id) : '', movie.imdb_id].filter(Boolean);
  if (!ids.length) return false;
  if (movie.trakt_type === 'episode' && movie.season_number !== undefined && movie.episode_number !== undefined) {
    return ids.some((id) => watchedKeys.has(`tv:${id}:s${movie.season_number}:e${movie.episode_number}`));
  }
  if (movie.trakt_type === 'season' && movie.season_number !== undefined) {
    return ids.some((id) => watchedKeys.has(`tv:${id}:s${movie.season_number}`));
  }
  return ids.some((id) => watchedKeys.has(`${movie.media_type}:${id}`));
}

export function toMovieSummary(item: MediaLibraryItem | WatchlistEntry): MovieSummary {
  return legacyRowToMovieSummary(item);
}

export function formatRemaining(posMs: number, durMs: number): string {
  if (!durMs || durMs <= 0) return 'In progress';
  const leftMin = Math.max(1, Math.round((durMs - posMs) / 60000));
  return `${leftMin}m left`;
}
