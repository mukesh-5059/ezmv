import { useCallback, useEffect, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { ArrowLeft } from 'lucide-react';
import type { DashboardId, Genre, LaneFilters, MovieSummary } from '../types/api';
import { apiClient } from '../lib/apiClient';
import { MediaCard } from '../components/MediaCard';

export function LaneGridPage() {
  const { dashboardId = 'tamil', laneId = '' } = useParams<{ dashboardId: DashboardId; laneId: string }>();
  const location = useLocation();
  const navigate = useNavigate();
  const initialTitle = (location.state as { title?: string } | null)?.title || laneId.replace(/_/g, ' ');

  const [title, setTitle] = useState(initialTitle);
  const [items, setItems] = useState<MovieSummary[]>([]);
  const [genres, setGenres] = useState<Genre[]>([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [filters, setFilters] = useState<LaneFilters>({ media_type: 'all', sort_by: 'popular' });

  useEffect(() => {
    apiClient.getGenres().then(setGenres).catch(() => {});
  }, []);

  const fetchPage = useCallback(
    async (targetPage: number, append: boolean) => {
      if (append) setLoadingMore(true);
      else setLoading(true);
      try {
        const res = await apiClient.getLaneItems(dashboardId as DashboardId, laneId, targetPage, filters);
        setTitle(res.title || initialTitle);
        setItems((prev) => (append ? [...prev, ...res.items] : res.items));
        setPage(res.page);
        setHasMore(res.has_more);
      } finally {
        setLoading(false);
        setLoadingMore(false);
      }
    },
    [dashboardId, laneId, filters, initialTitle],
  );

  useEffect(() => {
    fetchPage(1, false);
  }, [fetchPage]);

  return (
    <div className="px-4 sm:px-7 py-6 space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={() => navigate(-1)}
            aria-label="Back"
            className="flex h-10 w-10 items-center justify-center rounded-xl bg-[#131418] border border-[#1C1D24] text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white cursor-pointer"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <h1 className="text-2xl font-bold capitalize text-white">{title}</h1>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <select
            aria-label="Media type"
            value={filters.media_type || 'all'}
            onChange={(e) => setFilters((f) => ({ ...f, media_type: e.target.value as LaneFilters['media_type'] }))}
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
            value={filters.sort_by || 'popular'}
            onChange={(e) => setFilters((f) => ({ ...f, sort_by: e.target.value as LaneFilters['sort_by'] }))}
            className="h-9 rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white"
          >
            <option value="popular">Popular</option>
            <option value="top_rated">Top Rated</option>
            <option value="newest">Newest</option>
            <option value="oldest">Oldest</option>
            <option value="title">Title A–Z</option>
          </select>
        </div>
      </div>

      {loading ? (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5 animate-pulse">
          {Array.from({ length: 12 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      ) : items.length === 0 ? (
        <div className="py-16 text-center text-sm text-[#9E9EA7]">No titles match those filters.</div>
      ) : (
        <>
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
            {items.map((m) => (
              <MediaCard key={`${m.media_type}:${m.tmdb_id || m.imdb_id}`} movie={m} />
            ))}
          </div>

          {hasMore && (
            <div className="pt-4 flex justify-center">
              <button
                type="button"
                disabled={loadingMore}
                onClick={() => fetchPage(page + 1, true)}
                className="px-6 py-2.5 rounded-xl bg-[#1C1D24] border border-[#30323E] text-sm font-semibold text-white hover:bg-[#252730] disabled:opacity-50 cursor-pointer"
              >
                {loadingMore ? 'Loading…' : 'Load More'}
              </button>
            </div>
          )}
        </>
      )}
    </div>
  );
}
