import { openDB, type DBSchema, type IDBPDatabase, type IDBPTransaction, type StoreNames } from 'idb';
import type {
  EpisodeProgressRecord,
  MediaLibraryItem,
  MediaType,
  MovieSummary,
  TraktListSummary,
  WatchlistEntry,
} from '../types';

export interface EzMvDbSchema extends DBSchema {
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

export const DB_NAME = 'ezmv-library';
export const DB_VERSION = 2;

export interface MigrationProgress {
  fromVersion: number;
  toVersion: number;
  error: string | null;
}

interface LegacyMovieFields {
  imdbId?: string;
  tmdbId?: number | null;
  mediaType?: MediaType;
  title?: string;
  posterPath?: string;
  backdropPath?: string;
  overview?: string;
  releaseDate?: string;
  ratingScore?: number;
  voteCount?: number;
  genres?: string[];
  originalLanguage?: string;
  movie?: MovieSummary;
}

type UpgradeTx = IDBPTransaction<EzMvDbSchema, StoreNames<EzMvDbSchema>[], 'versionchange'>;

export function legacyRowToMovieSummary(row: LegacyMovieFields): MovieSummary {
  if (row.movie && typeof row.movie === 'object') return row.movie;
  const genreNames = Array.isArray(row.genres) ? row.genres : [];
  return {
    imdb_id: row.imdbId || '',
    tmdb_id: row.tmdbId ?? null,
    title: row.title || '',
    overview: row.overview || '',
    release_date: row.releaseDate || '',
    poster_path: row.posterPath || '',
    backdrop_path: row.backdropPath || '',
    rating_score: row.ratingScore ?? 0,
    vote_count: row.voteCount ?? 0,
    media_type: row.mediaType === 'tv' ? 'tv' : 'movie',
    genres: genreNames.map((name) => ({ slug: name.toLowerCase().replace(/\s+/g, '-'), name })),
    original_language: row.originalLanguage || '',
    runtime: 0,
  };
}

export function migrateLibraryItem(raw: LegacyMovieFields & Partial<MediaLibraryItem>): MediaLibraryItem {
  const movie = legacyRowToMovieSummary(raw);
  return {
    mediaKey: raw.mediaKey || (movie.tmdb_id ? `${movie.media_type}:tmdb:${movie.tmdb_id}` : `${movie.media_type}:imdb:${movie.imdb_id}`),
    movie,
    seriesStatus: raw.seriesStatus ?? null,
    isOngoing: raw.isOngoing ?? false,
    seasons: Array.isArray(raw.seasons) ? raw.seasons : [],
    releasedEpisodes: raw.releasedEpisodes && typeof raw.releasedEpisodes === 'object' ? raw.releasedEpisodes : {},
    libraryState: raw.libraryState || 'none',
    activeSeason: raw.activeSeason ?? null,
    activeEpisode: raw.activeEpisode ?? null,
    activePositionMs: raw.activePositionMs ?? 0,
    activeDurationMs: raw.activeDurationMs ?? 0,
    lastWatchedSeason: raw.lastWatchedSeason ?? null,
    lastWatchedEpisode: raw.lastWatchedEpisode ?? null,
    updatedAt: raw.updatedAt ?? Date.now(),
  };
}

export function migrateWatchlistEntry(raw: LegacyMovieFields & Partial<WatchlistEntry>): WatchlistEntry {
  const movie = legacyRowToMovieSummary(raw);
  return {
    mediaKey: raw.mediaKey || (movie.tmdb_id ? `${movie.media_type}:tmdb:${movie.tmdb_id}` : `${movie.media_type}:imdb:${movie.imdb_id}`),
    movie,
    addedAt: raw.addedAt ?? Date.now(),
  };
}

function ensureBaseStores(db: IDBPDatabase<EzMvDbSchema>) {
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
  if (!db.objectStoreNames.contains('starred_lists')) db.createObjectStore('starred_lists', { keyPath: 'id' });
  if (!db.objectStoreNames.contains('favorite_actors')) db.createObjectStore('favorite_actors', { keyPath: 'tmdbId' });
}

const MIGRATIONS: Record<number, (tx: UpgradeTx) => Promise<void>> = {
  2: async (tx) => {
    const mediaStore = tx.objectStore('media_items');
    const mediaRows = await mediaStore.getAll();
    for (const row of mediaRows) {
      if (!(row as LegacyMovieFields).movie) await mediaStore.put(migrateLibraryItem(row));
    }

    const watchlistStore = tx.objectStore('watchlist');
    const watchlistRows = await watchlistStore.getAll();
    for (const row of watchlistRows) {
      if (!(row as LegacyMovieFields).movie) await watchlistStore.put(migrateWatchlistEntry(row));
    }
  },
};

function peekExistingDbVersion(): Promise<number> {
  return new Promise((resolve) => {
    if (typeof indexedDB === 'undefined') return resolve(0);
    const req = indexedDB.open(DB_NAME);
    let createdBlank = false;
    req.onupgradeneeded = () => {
      createdBlank = true;
      req.transaction?.abort();
    };
    req.onsuccess = () => {
      const version = req.result.version;
      req.result.close();
      resolve(createdBlank ? 0 : version);
    };
    req.onerror = () => resolve(0);
    req.onblocked = () => resolve(0);
  });
}

let dbPromise: Promise<IDBPDatabase<EzMvDbSchema>> | null = null;

export function getDb(): Promise<IDBPDatabase<EzMvDbSchema>> {
  if (!dbPromise) {
    dbPromise = openDB<EzMvDbSchema>(DB_NAME, DB_VERSION, {
      async upgrade(db, oldVersion, _newVersion, tx) {
        ensureBaseStores(db);
        if (oldVersion > 0) {
          for (let v = oldVersion + 1; v <= DB_VERSION; v++) {
            const step = MIGRATIONS[v];
            if (step) await step(tx);
          }
        }
      },
    });
  }
  return dbPromise;
}

export async function initializeDatabase(
  onMigrationStart?: (info: MigrationProgress) => void,
): Promise<void> {
  const existingVersion = await peekExistingDbVersion();
  const needsUpgrade = existingVersion > 0 && existingVersion < DB_VERSION;

  if (needsUpgrade && onMigrationStart) {
    onMigrationStart({ fromVersion: existingVersion, toVersion: DB_VERSION, error: null });
  }

  try {
    const dbOpen = getDb();
    if (needsUpgrade) {
      await Promise.all([dbOpen, new Promise((r) => setTimeout(r, 650))]);
    } else {
      await dbOpen;
    }
  } catch (err) {
    dbPromise = null;
    throw err;
  }
}
