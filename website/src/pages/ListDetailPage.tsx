import { useCallback, useEffect, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { ArrowLeft, Star } from 'lucide-react';
import type { Genre, ListFilters, MovieSummary, TraktListSummary } from '../types/api';
import { apiClient } from '../lib/apiClient';
import { traktClient } from '../lib/traktClient';
import { storage } from '../lib/storage';
import { MediaCard } from '../components/MediaCard';

export function ListDetailPage() {
  const { listId: listIdParam = '' } = useParams<{ listId: string }>();
  const listId = Number(listIdParam);
  const location = useLocation();
  const navigate = useNavigate();

  const stateList = (location.state as { list?: TraktListSummary } | null)?.list;
  const [listInfo] = useState<TraktListSummary>(
    stateList || { id: listId, name: `List #${listId}`, description: '', user_name: '', slug: '', item_count: 0, likes: 0 },
  );
  const [starred, setStarred] = useState(false);
  const [genres, setGenres] = useState<Genre[]>([]);
  const [filters, setFilters] = useState<ListFilters>({ media_type: 'all', sort_by: 'rank' });
  const [items, setItems] = useState<MovieSummary[]>([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    storage.isListStarred(listId).then(setStarred);
    apiClient.getGenres().then(setGenres).catch(() => {});
  }, [listId]);

  const loadPage = useCallback(
    async (targetPage: number, append: boolean) => {
      setLoading(true);
      try {
        const res = await traktClient.getListItems(listId, targetPage, filters);
        setItems((prev) => (append ? [...prev, ...res.items] : res.items));
        setPage(res.page);
        setHasMore(res.has_more);
      } finally {
        setLoading(false);
      }
    },
    [listId, filters],
  );

  useEffect(() => {
    loadPage(1, false);
  }, [loadPage]);

  async function toggleStar() {
    const next = await storage.toggleStarredList(listInfo);
    setStarred(next);
  }

  return (
    <div className="px-4 sm:px-7 py-6 space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-3 min-w-0">
          <button
            type="button"
            onClick={() => navigate(-1)}
            aria-label="Back"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#1C1D24] text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white cursor-pointer"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <div className="min-w-0">
            <h1 className="truncate text-2xl font-bold text-white">{listInfo.name}</h1>
            {listInfo.user_name && <p className="text-xs text-[#9E9EA7]">Curated by {listInfo.user_name}</p>}
          </div>
        </div>

        <button
          type="button"
          onClick={toggleStar}
          className={`inline-flex items-center gap-2 rounded-lg border px-3.5 py-2 text-xs font-semibold cursor-pointer ${
            starred
              ? 'bg-[#E50914]/15 border-[#E50914] text-[#E50914]'
              : 'bg-[#131418] border-[#252730] text-[#E0E0E6]'
          }`}
        >
          <Star className={`h-3.5 w-3.5 ${starred ? 'fill-current' : ''}`} />
          <span>{starred ? 'Starred' : 'Star List'}</span>
        </button>
      </div>

      <div className="flex flex-wrap items-center gap-2.5">
        <select
          aria-label="Media type"
          value={filters.media_type || 'all'}
          onChange={(e) => setFilters((f) => ({ ...f, media_type: e.target.value as ListFilters['media_type'] }))}
          className="h-9 rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white"
        >
          <option value="all">All Types</option>
          <option value="movie">Movies</option>
          <option value="tv">TV Shows</option>
        </select>
        <select
          aria-label="Genre"
          value={filters.genre || ''}
          onChange={(e) => setFilters((f) => ({ ...f, genre: e.target.value || undefined }))}
          className="h-9 rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white"
        >
          <option value="">All Genres</option>
          {genres.map((g) => (
            <option key={g.slug} value={g.slug}>
              {g.name}
            </option>
          ))}
        </select>
        <select
          aria-label="Sort by"
          value={filters.sort_by || 'rank'}
          onChange={(e) => setFilters((f) => ({ ...f, sort_by: e.target.value as ListFilters['sort_by'] }))}
          className="h-9 rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white"
        >
          <option value="rank">List Order</option>
          <option value="popularity">Popular</option>
          <option value="released">Newest</option>
          <option value="title">Title</option>
        </select>
      </div>

      {loading && items.length === 0 ? (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5 animate-pulse">
          {Array.from({ length: 12 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      ) : items.length === 0 ? (
        <div className="py-16 text-center text-sm text-[#9E9EA7]">No matching titles in this list page.</div>
      ) : (
        <>
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
            {items.map((m) => (
              <MediaCard key={`${m.media_type}:${m.tmdb_id || m.imdb_id}`} movie={m} />
            ))}
          </div>
          {hasMore && (
            <div className="flex justify-center pt-4">
              <button
                type="button"
                disabled={loading}
                onClick={() => loadPage(page + 1, true)}
                className="px-6 py-2.5 rounded-xl bg-[#1C1D24] border border-[#30323E] text-sm font-semibold text-white hover:bg-[#252730] cursor-pointer"
              >
                {loading ? 'Loading…' : 'Load More'}
              </button>
            </div>
          )}
        </>
      )}
    </div>
  );
}
