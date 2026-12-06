import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ListVideo, Star, Trash2 } from 'lucide-react';
import type { MediaLibraryItem, TraktListSummary, WatchlistEntry } from '../types';
import { storage, toMovieSummary } from '../lib/storage';
import { MediaCard } from '../components/MediaCard';

type LibraryTab = 'continue' | 'watchlist' | 'history' | 'lists';

export function LibraryPage() {
  const navigate = useNavigate();
  const [tab, setTab] = useState<LibraryTab>('continue');
  const [continueItems, setContinueItems] = useState<MediaLibraryItem[]>([]);
  const [historyItems, setHistoryItems] = useState<MediaLibraryItem[]>([]);
  const [watchlist, setWatchlist] = useState<WatchlistEntry[]>([]);
  const [starredLists, setStarredLists] = useState<TraktListSummary[]>([]);
  const [loading, setLoading] = useState(true);

  const loadAll = useCallback(async () => {
    setLoading(true);
    try {
      const [cw, hist, wl, lists] = await Promise.all([
        storage.getContinueWatching(),
        storage.getLibraryHistory(),
        storage.getWatchlist(),
        storage.getStarredLists(),
      ]);
      setContinueItems(cw);
      setHistoryItems(hist);
      setWatchlist(wl);
      setStarredLists(lists);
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
    <div className="px-4 sm:px-7 py-6 space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <h1 className="text-2xl font-bold text-white">My Library</h1>
        {historyItems.length > 0 && (
          <button
            type="button"
            onClick={clearHistory}
            className="inline-flex items-center gap-1.5 rounded-lg bg-[#131418] border border-[#252730] px-3 py-1.5 text-xs font-semibold text-[#9E9EA7] hover:text-white cursor-pointer"
          >
            <Trash2 className="h-3.5 w-3.5" />
            <span>Clear Watch History</span>
          </button>
        )}
      </div>

      <div className="flex flex-wrap gap-2">
        {(
          [
            ['continue', `Continue Watching (${continueItems.length})`],
            ['watchlist', `Watchlist (${watchlist.length})`],
            ['history', `History (${historyItems.length})`],
            ['lists', `Starred Lists (${starredLists.length})`],
          ] as [LibraryTab, string][]
        ).map(([id, label]) => (
          <button
            key={id}
            type="button"
            onClick={() => setTab(id)}
            className={`px-4 py-2 rounded-lg text-sm font-semibold tabular-nums cursor-pointer ${
              tab === id
                ? 'bg-[#E50914] text-white'
                : 'bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white'
            }`}
          >
            {label}
          </button>
        ))}
      </div>

      {loading ? (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5 animate-pulse">
          {Array.from({ length: 6 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      ) : tab === 'continue' ? (
        continueItems.length === 0 ? (
          <EmptyState message="Nothing in progress yet. Start playing any movie or episode from Home." />
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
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
        )
      ) : tab === 'watchlist' ? (
        watchlist.length === 0 ? (
          <EmptyState message="Your watchlist is empty. Tap + Watchlist on any title to save it here." />
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
            {watchlist.map((item) => (
              <MediaCard key={item.mediaKey} movie={toMovieSummary(item)} />
            ))}
          </div>
        )
      ) : tab === 'history' ? (
        historyItems.length === 0 ? (
          <EmptyState message="No watch history recorded in this browser yet." />
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
            {historyItems.map((item) => (
              <MediaCard
                key={item.mediaKey}
                movie={toMovieSummary(item)}
                isWatched={item.libraryState === 'completed' || item.libraryState === 'caught_up'}
              />
            ))}
          </div>
        )
      ) : starredLists.length === 0 ? (
        <EmptyState message="No starred lists yet. Browse Curated Lists under Search to save lists." />
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
          {starredLists.map((list) => (
            <button
              key={list.id}
              type="button"
              onClick={() => navigate(`/list/${list.id}`, { state: { list } })}
              className="text-left rounded-xl bg-[#131418] border border-[#1C1D24] p-4 hover:border-[#30323E] space-y-2 cursor-pointer"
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
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

function EmptyState({ message }: { message: string }) {
  return (
    <div className="rounded-2xl bg-[#131418] border border-[#1C1D24] py-16 px-6 text-center text-sm text-[#9E9EA7]">
      {message}
    </div>
  );
}
