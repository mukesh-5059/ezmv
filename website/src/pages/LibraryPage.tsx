import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ListVideo, Play, Settings, Star, Trash2 } from 'lucide-react';
import type { MediaLibraryItem, TraktListSummary, WatchlistEntry } from '../types';
import { formatRemaining, storage, toMovieSummary } from '../lib/storage';
import { cacheMovieSummary } from '../lib/movieCache';
import { tmdbSize } from '../lib/tmdbImage';
import { MediaCard } from '../components/MediaCard';
import { ActorPosterCard } from '../components/ActorPosterCard';

type LibraryTab = 'continue' | 'watchlist' | 'history' | 'lists' | 'actors';
type FavoriteActor = { tmdbId: number; name?: string; profilePath?: string | null; addedAt: number };

export function LibraryPage() {
  const navigate = useNavigate();
  const [tab, setTab] = useState<LibraryTab>('continue');
  const [continueItems, setContinueItems] = useState<MediaLibraryItem[]>([]);
  const [historyItems, setHistoryItems] = useState<MediaLibraryItem[]>([]);
  const [watchlist, setWatchlist] = useState<WatchlistEntry[]>([]);
  const [starredLists, setStarredLists] = useState<TraktListSummary[]>([]);
  const [favoriteActors, setFavoriteActors] = useState<FavoriteActor[]>([]);
  const [loading, setLoading] = useState(true);

  const loadAll = useCallback(async () => {
    setLoading(true);
    try {
      const [cw, hist, wl, lists, actors] = await Promise.all([
        storage.getContinueWatching(),
        storage.getLibraryHistory(),
        storage.getWatchlist(),
        storage.getStarredLists(),
        storage.getFavoriteActors(),
      ]);
      setContinueItems(cw);
      setHistoryItems(hist);
      setWatchlist(wl);
      setStarredLists(lists);
      setFavoriteActors(actors);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadAll();
  }, [loadAll]);

  async function clearHistory() {
    await storage.clearAllHistory();
    await loadAll();
  }

  return (
    <div className="px-3.5 sm:px-7 py-4 sm:py-6 space-y-5 sm:space-y-6">
      <div className="flex items-center justify-between gap-3">
        <h1 className="text-xl sm:text-2xl font-bold text-white">My Library</h1>
        <div className="flex items-center gap-2">
          {historyItems.length > 0 && (
            <button
              type="button"
              onClick={clearHistory}
              aria-label="Clear Watch History"
              className="inline-flex h-10 sm:h-auto items-center gap-1.5 rounded-lg bg-[#131418] border border-[#252730] px-3 py-1.5 text-xs font-semibold text-[#9E9EA7] hover:text-white active:scale-[0.97] cursor-pointer"
            >
              <Trash2 className="h-3.5 w-3.5" />
              <span className="hidden min-[380px]:inline">Clear History</span>
            </button>
          )}
          <button
            type="button"
            onClick={() => navigate('/settings')}
            aria-label="Settings"
            className="md:hidden flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-[#131418] border border-[#252730] text-[#E0E0E6] active:scale-[0.95] cursor-pointer"
          >
            <Settings className="h-4 w-4" />
          </button>
        </div>
      </div>

      <div className="flex flex-nowrap overflow-x-auto hide-scrollbar sm:flex-wrap gap-2 pb-0.5 -mx-3.5 px-3.5 sm:mx-0 sm:px-0">
        {(
          [
            ['continue', `Continue (${continueItems.length})`, `Continue Watching (${continueItems.length})`],
            ['watchlist', `Watchlist (${watchlist.length})`, `Watchlist (${watchlist.length})`],
            ['history', `History (${historyItems.length})`, `History (${historyItems.length})`],
            ['lists', `Lists (${starredLists.length})`, `Starred Lists (${starredLists.length})`],
            ['actors', `Actors (${favoriteActors.length})`, `Favorite Actors (${favoriteActors.length})`],
          ] as [LibraryTab, string, string][]
        ).map(([id, shortLabel, fullLabel]) => (
          <button
            key={id}
            type="button"
            onClick={() => setTab(id)}
            className={`min-h-[40px] sm:min-h-0 shrink-0 whitespace-nowrap px-3.5 sm:px-4 py-2 rounded-lg text-xs sm:text-sm font-semibold tabular-nums active:scale-[0.97] cursor-pointer ${
              tab === id
                ? 'bg-[#E50914] text-white'
                : 'bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white'
            }`}
          >
            <span className="sm:hidden">{shortLabel}</span>
            <span className="hidden sm:inline">{fullLabel}</span>
          </button>
        ))}
      </div>

      {loading ? (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5 animate-pulse">
          {Array.from({ length: 6 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      ) : tab === 'continue' ? (
        continueItems.length === 0 ? (
          <EmptyState
            message="Nothing in progress yet. Start playing any movie or episode from Home."
            actionLabel="Browse Home"
            onAction={() => navigate('/')}
          />
        ) : (
          <>
            <div className="flex flex-col gap-2.5 md:hidden">
              {continueItems.map((item) => {
                const summary = toMovieSummary(item);
                const ratio = item.activeDurationMs > 0 ? item.activePositionMs / item.activeDurationMs : 0.05;
                const sub =
                  summary.media_type === 'tv' && item.activeSeason && item.activeEpisode
                    ? `S${item.activeSeason} E${item.activeEpisode} · ${formatRemaining(
                        item.activePositionMs,
                        item.activeDurationMs,
                      )}`
                    : formatRemaining(item.activePositionMs, item.activeDurationMs);
                const openPlay = () => {
                  cacheMovieSummary(summary);
                  navigate(`/play/${summary.media_type}/${summary.imdb_id || summary.tmdb_id}`, {
                    state: {
                      movie: summary,
                      season: item.activeSeason ?? undefined,
                      episode: item.activeEpisode ?? undefined,
                      initialPositionSec: Math.floor(item.activePositionMs / 1000),
                    },
                  });
                };
                const openDetails = () => {
                  cacheMovieSummary(summary);
                  if (summary.tmdb_id && summary.tmdb_id > 0) {
                    navigate(`/details/${summary.media_type}/${summary.tmdb_id}`, { state: { movie: summary } });
                  }
                };
                return (
                  <div
                    key={item.mediaKey}
                    className="grid grid-cols-[104px_minmax(0,1fr)_auto] items-center gap-3 rounded-xl bg-[#131418] border border-[#1C1D24] p-2.5"
                  >
                    <button
                      type="button"
                      onClick={openPlay}
                      aria-label={`Resume ${summary.title}`}
                      className="relative h-16 w-[104px] overflow-hidden rounded-lg bg-[#0E1015] cursor-pointer active:scale-[0.97]"
                    >
                      {(summary.backdrop_path || summary.poster_path) && (
                        <img
                          src={tmdbSize(summary.backdrop_path || summary.poster_path, 'w300')}
                          alt={summary.title}
                          loading="lazy"
                          decoding="async"
                          className="h-full w-full object-cover"
                        />
                      )}
                      <div className="absolute inset-x-0 bottom-0 h-1 bg-[#252730]">
                        <div
                          className="h-full bg-[#E50914]"
                          style={{ width: `${Math.min(100, Math.max(5, Math.round(ratio * 100)))}%` }}
                        />
                      </div>
                    </button>

                    <button type="button" onClick={openDetails} className="min-w-0 text-left cursor-pointer">
                      <div className="line-clamp-1 text-sm font-semibold text-white">{summary.title}</div>
                      <div className="truncate text-xs text-[#9E9EA7] tabular-nums mt-0.5">{sub}</div>
                    </button>

                    <button
                      type="button"
                      onClick={openPlay}
                      aria-label={`Play ${summary.title}`}
                      className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-[#E50914] text-white active:scale-[0.95] cursor-pointer"
                    >
                      <Play className="h-4 w-4 fill-current" />
                    </button>
                  </div>
                );
              })}
            </div>

            <div className="hidden md:grid md:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
              {continueItems.map((item) => {
                const summary = toMovieSummary(item);
                const ratio = item.activeDurationMs > 0 ? item.activePositionMs / item.activeDurationMs : 0;
                const sub =
                  summary.media_type === 'tv' && item.activeSeason && item.activeEpisode
                    ? `S${item.activeSeason} E${item.activeEpisode}`
                    : undefined;
                return (
                  <MediaCard
                    key={item.mediaKey}
                    movie={summary}
                    progressRatio={ratio}
                    subtitle={sub}
                    onClick={() =>
                      navigate(`/play/${summary.media_type}/${summary.imdb_id || summary.tmdb_id}`, {
                        state: {
                          movie: summary,
                          season: item.activeSeason ?? undefined,
                          episode: item.activeEpisode ?? undefined,
                          initialPositionSec: Math.floor(item.activePositionMs / 1000),
                        },
                      })
                    }
                  />
                );
              })}
            </div>
          </>
        )
      ) : tab === 'watchlist' ? (
        watchlist.length === 0 ? (
          <EmptyState message="Your watchlist is empty. Tap + Watchlist on any title to save it here." />
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5">
            {watchlist.map((item) => (
              <MediaCard key={item.mediaKey} movie={toMovieSummary(item)} />
            ))}
          </div>
        )
      ) : tab === 'history' ? (
        historyItems.length === 0 ? (
          <EmptyState message="No watch history recorded in this browser yet." />
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5">
            {historyItems.map((item) => (
              <MediaCard
                key={item.mediaKey}
                movie={toMovieSummary(item)}
                isWatched={item.libraryState === 'completed' || item.libraryState === 'caught_up'}
              />
            ))}
          </div>
        )
      ) : tab === 'lists' ? (
        starredLists.length === 0 ? (
          <EmptyState message="No starred lists yet. Browse Curated Lists under Search to save lists." />
        ) : (
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3 sm:gap-4">
            {starredLists.map((list) => (
              <button
                key={list.id}
                type="button"
                onClick={() => navigate(`/list/${list.id}`, { state: { list } })}
                className="relative text-left rounded-xl bg-[#131418] border border-[#1C1D24] p-4 hover:border-[#30323E] space-y-2 active:scale-[0.99] cursor-pointer"
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2 min-w-0">
                    <ListVideo className="h-4 w-4 text-[#E50914] shrink-0" />
                    <span className="truncate text-sm font-bold text-white">{list.name}</span>
                  </div>
                  <Star className="h-3.5 w-3.5 text-[#E50914] fill-[#E50914] shrink-0" />
                </div>
                {list.description && <p className="text-xs text-[#9E9EA7] line-clamp-2">{list.description}</p>}
                <div className="text-xs text-[#6E717E] tabular-nums">{list.item_count} titles</div>
                <div aria-hidden="true" data-silk-platform="" className="pointer-events-none absolute inset-x-0 bottom-0 h-px" />
              </button>
            ))}
          </div>
        )
      ) : favoriteActors.length === 0 ? (
        <EmptyState
          message="No favorite actors yet. Search under the Actors tab and tap Favorite on any profile."
          actionLabel="Search Actors"
          onAction={() => navigate('/search?mode=actors')}
        />
      ) : (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5">
          {favoriteActors.map((actor) => (
            <ActorPosterCard key={actor.tmdbId} tmdbId={actor.tmdbId} name={actor.name} profilePath={actor.profilePath} />
          ))}
        </div>
      )}
    </div>
  );
}

function EmptyState({
  message,
  actionLabel,
  onAction,
}: {
  message: string;
  actionLabel?: string;
  onAction?: () => void;
}) {
  return (
    <div className="rounded-2xl bg-[#131418] border border-[#1C1D24] py-14 px-6 text-center space-y-4">
      <p className="text-sm text-[#9E9EA7]">{message}</p>
      {actionLabel && onAction && (
        <button
          type="button"
          onClick={onAction}
          className="inline-flex min-h-[44px] items-center justify-center rounded-xl bg-[#E50914] px-5 py-2.5 text-sm font-bold text-white hover:bg-[#FF3B30] active:scale-[0.98] cursor-pointer"
        >
          {actionLabel}
        </button>
      )}
    </div>
  );
}
