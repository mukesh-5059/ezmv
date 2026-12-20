import { useCallback, useEffect, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { ArrowLeft, SlidersHorizontal } from 'lucide-react';
import type { DashboardId, Genre, LaneFilters, MovieSummary } from '../types';
import { apiClient } from '../lib/apiClient';
import { MediaCard } from '../components/MediaCard';
import { MobileFilterSheet } from '../components/MobileFilterSheet';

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
  const [filterOpen, setFilterOpen] = useState(false);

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

  const activeFilterCount =
    (filters.media_type && filters.media_type !== 'all' ? 1 : 0) +
    (filters.genre ? 1 : 0) +
    (filters.sort_by && filters.sort_by !== 'popular' ? 1 : 0);

  const filterSelects = (mobile: boolean) => {
    const cls = mobile
      ? 'h-12 w-full rounded-xl bg-[#131418] border border-[#252730] px-3.5 text-base text-white'
      : 'h-9 w-auto rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white';
    return (
      <>
        <select
          aria-label="Media type"
          value={filters.media_type || 'all'}
          onChange={(e) => setFilters((f) => ({ ...f, media_type: e.target.value as LaneFilters['media_type'] }))}
          className={cls}
        >
          <option value="all">All Types</option>
          <option value="movie">Movies</option>
          <option value="tv">TV Shows</option>
        </select>

        <select
          aria-label="Genre"
          value={filters.genre || ''}
          onChange={(e) => setFilters((f) => ({ ...f, genre: e.target.value || undefined }))}
          className={cls}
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
          className={cls}
        >
          <option value="popular">Popular</option>
          <option value="top_rated">Top Rated</option>
          <option value="newest">Newest</option>
          <option value="oldest">Oldest</option>
          <option value="title">Title A–Z</option>
        </select>
      </>
    );
  };

  return (
    <div className="px-3.5 sm:px-7 py-4 sm:py-6 space-y-5 sm:space-y-6">
      <div className="flex items-center justify-between gap-3">
        <div className="flex items-center gap-3 min-w-0">
          <button
            type="button"
            onClick={() => navigate(-1)}
            aria-label="Back"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#1C1D24] text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white active:scale-[0.95] cursor-pointer"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <h1 className="truncate text-lg sm:text-2xl font-bold capitalize text-white">{title}</h1>
        </div>

        <button
          type="button"
          onClick={() => setFilterOpen(true)}
          aria-label="Open filters"
          className={`md:hidden relative inline-flex h-10 shrink-0 items-center gap-1.5 rounded-lg border px-3 text-xs font-semibold cursor-pointer active:scale-[0.95] ${
            activeFilterCount > 0
              ? 'bg-[#E50914]/15 border-[#E50914] text-white'
              : 'bg-[#131418] border-[#252730] text-[#E0E0E6]'
          }`}
        >
          <SlidersHorizontal className="h-3.5 w-3.5" />
          <span>Filters{activeFilterCount > 0 ? ` (${activeFilterCount})` : ''}</span>
        </button>

        <div className="hidden md:flex flex-wrap items-center gap-2.5">{filterSelects(false)}</div>
      </div>

      <MobileFilterSheet
        open={filterOpen}
        onClose={() => setFilterOpen(false)}
        hasActiveFilters={activeFilterCount > 0}
        onReset={() => setFilters({ media_type: 'all', sort_by: 'popular' })}
      >
        {filterSelects(true)}
      </MobileFilterSheet>

      {loading ? (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5 animate-pulse">
          {Array.from({ length: 12 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      ) : items.length === 0 ? (
        <div className="py-16 text-center text-sm text-[#9E9EA7]">No titles match those filters.</div>
      ) : (
        <>
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5">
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
                className="min-h-[44px] px-6 py-2.5 rounded-xl bg-[#1C1D24] border border-[#30323E] text-sm font-semibold text-white hover:bg-[#252730] disabled:opacity-50 cursor-pointer"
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
