import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { Clock, ListVideo, Search, Star, X } from 'lucide-react';
import type { Genre, MovieSummary, SearchFilters, TraktListSummary } from '../types/api';
import { apiClient } from '../lib/apiClient';
import { traktClient } from '../lib/traktClient';
import { storage } from '../lib/storage';
import { MediaCard } from '../components/MediaCard';

export function SearchPage() {
  const [searchParams, setSearchParams] = useSearchParams();
  const navigate = useNavigate();

  const initialQuery = searchParams.get('q') || '';
  const [queryInput, setQueryInput] = useState(initialQuery);
  const [submittedQuery, setSubmittedQuery] = useState(initialQuery);
  const [mode, setMode] = useState<'titles' | 'lists'>('titles');

  const [genres, setGenres] = useState<Genre[]>([]);
  const [filters, setFilters] = useState<SearchFilters>({ media_type: 'all' });
  const [history, setHistory] = useState<string[]>(() => storage.getSearchHistory());

  const [movies, setMovies] = useState<MovieSummary[]>([]);
  const [lists, setLists] = useState<TraktListSummary[]>([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    apiClient.getGenres().then(setGenres).catch(() => {});
  }, []);

  useEffect(() => {
    const q = searchParams.get('q') || '';
    setQueryInput(q);
    setSubmittedQuery(q);
  }, [searchParams]);

  const runSearch = useCallback(
    async (targetPage: number, append: boolean) => {
      setLoading(true);
      setError(null);
      try {
        if (mode === 'titles') {
          const res = await apiClient.searchCatalog(submittedQuery, targetPage, filters);
          setMovies((prev) => (append ? [...prev, ...res.items] : res.items));
          setPage(res.page);
          setHasMore(res.has_more);
        } else {
          const res = submittedQuery.trim()
            ? await traktClient.searchLists(submittedQuery, targetPage)
            : await traktClient.getPopularLists(targetPage);
          setLists((prev) => (append ? [...prev, ...res.items] : res.items));
          setPage(res.page);
          setHasMore(res.has_more);
        }
      } catch (err) {
        setError(err instanceof Error ? err.message : 'Search failed');
      } finally {
        setLoading(false);
      }
    },
    [mode, submittedQuery, filters],
  );

  useEffect(() => {
    runSearch(1, false);
  }, [runSearch]);

  function handleSubmit(e: FormEvent) {
    e.preventDefault();
    const clean = queryInput.trim();
    if (clean) setHistory(storage.addSearchHistory(clean));
    setSubmittedQuery(clean);
    setSearchParams(clean ? { q: clean } : {});
  }

  function applyHistory(q: string) {
    setQueryInput(q);
    setSubmittedQuery(q);
    setSearchParams({ q });
  }

  return (
    <div className="px-4 sm:px-7 py-6 space-y-6">
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
        <h1 className="text-2xl font-bold text-white">Search &amp; Curated Lists</h1>

        <div className="inline-flex rounded-lg bg-[#131418] border border-[#1C1D24] p-1 gap-1 self-start">
          <button
            type="button"
            onClick={() => setMode('titles')}
            className={`px-4 py-1.5 rounded-md text-sm font-semibold cursor-pointer ${
              mode === 'titles' ? 'bg-[#E50914] text-white' : 'text-[#9E9EA7] hover:text-white'
            }`}
          >
            Movies &amp; Shows
          </button>
          <button
            type="button"
            onClick={() => setMode('lists')}
            className={`px-4 py-1.5 rounded-md text-sm font-semibold cursor-pointer ${
              mode === 'lists' ? 'bg-[#E50914] text-white' : 'text-[#9E9EA7] hover:text-white'
            }`}
          >
            Curated Lists
          </button>
        </div>
      </div>

      <form onSubmit={handleSubmit} className="flex flex-col sm:flex-row gap-3">
        <div className="relative flex-1">
          <Search className="h-4 w-4 text-[#6E717E] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
          <input
            type="search"
            value={queryInput}
            onChange={(e) => setQueryInput(e.target.value)}
            placeholder={mode === 'titles' ? 'Search movies, TV shows, anime…' : 'Search curated Trakt lists…'}
            className="w-full h-11 rounded-xl bg-[#131418] border border-[#252730] pl-10 pr-4 text-sm text-white placeholder-[#6E717E] focus:border-[#30323E] focus:outline-none"
          />
        </div>
        <button
          type="submit"
          className="h-11 px-6 rounded-xl bg-[#E50914] text-sm font-bold text-white hover:bg-[#FF3B30] cursor-pointer"
        >
          Search
        </button>
      </form>

      {history.length > 0 && (
        <div className="flex flex-wrap items-center gap-2">
          <span className="inline-flex items-center gap-1 text-xs text-[#6E717E]">
            <Clock className="h-3.5 w-3.5" />
            Recent:
          </span>
          {history.map((item) => (
            <span
              key={item}
              className="inline-flex items-center gap-1.5 rounded-full bg-[#131418] border border-[#1C1D24] px-3 py-1 text-xs text-[#E0E0E6]"
            >
              <button type="button" onClick={() => applyHistory(item)} className="hover:text-white cursor-pointer">
                {item}
              </button>
              <button
                type="button"
                aria-label={`Remove ${item}`}
                onClick={() => setHistory(storage.removeSearchHistoryItem(item))}
                className="text-[#6E717E] hover:text-white cursor-pointer"
              >
                <X className="h-3 w-3" />
              </button>
            </span>
          ))}
        </div>
      )}

      {mode === 'titles' && (
        <div className="flex flex-wrap items-center gap-2.5">
          <select
            aria-label="Media type"
            value={filters.media_type || 'all'}
            onChange={(e) => setFilters((f) => ({ ...f, media_type: e.target.value as SearchFilters['media_type'] }))}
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
            aria-label="Decade or year"
            value={filters.year || ''}
            onChange={(e) => setFilters((f) => ({ ...f, year: e.target.value ? Number(e.target.value) : undefined }))}
            className="h-9 rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white"
          >
            <option value="">Any Year</option>
            <option value="2020">2020s</option>
            <option value="2010">2010s</option>
            <option value="2000">2000s</option>
            <option value="1990">1990s</option>
            <option value="1980">Classic (&lt;1990)</option>
          </select>

          <select
            aria-label="Minimum rating"
            value={filters.min_rating || ''}
            onChange={(e) =>
              setFilters((f) => ({ ...f, min_rating: e.target.value ? Number(e.target.value) : undefined }))
            }
            className="h-9 rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm text-white"
          >
            <option value="">Any Rating</option>
            <option value="6">6.0+</option>
            <option value="7">7.0+</option>
            <option value="8">8.0+</option>
          </select>
        </div>
      )}

      {error ? (
        <div className="rounded-xl bg-[#131418] border border-[#252730] p-6 text-center text-sm text-[#E0E0E6]">
          {error}
        </div>
      ) : loading && page === 1 && ((mode === 'titles' && movies.length === 0) || (mode === 'lists' && lists.length === 0)) ? (
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5 animate-pulse">
          {Array.from({ length: 12 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      ) : mode === 'titles' ? (
        movies.length === 0 ? (
          <div className="py-16 text-center text-sm text-[#9E9EA7]">No titles found. Try adjusting filters.</div>
        ) : (
          <>
            <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
              {movies.map((m) => (
                <MediaCard key={`${m.media_type}:${m.tmdb_id || m.imdb_id}`} movie={m} />
              ))}
            </div>
            {hasMore && (
              <div className="flex justify-center pt-4">
                <button
                  type="button"
                  disabled={loading}
                  onClick={() => runSearch(page + 1, true)}
                  className="px-6 py-2.5 rounded-xl bg-[#1C1D24] border border-[#30323E] text-sm font-semibold text-white hover:bg-[#252730] cursor-pointer"
                >
                  {loading ? 'Loading…' : 'Load More'}
                </button>
              </div>
            )}
          </>
        )
      ) : lists.length === 0 ? (
        <div className="py-16 text-center text-sm text-[#9E9EA7]">No curated lists matched.</div>
      ) : (
        <>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
            {lists.map((list) => (
              <button
                key={list.id}
                type="button"
                onClick={() => navigate(`/list/${list.id}`, { state: { list } })}
                className="text-left rounded-xl bg-[#131418] border border-[#1C1D24] p-4 hover:border-[#30323E] transition-colors space-y-2 cursor-pointer"
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="flex items-center gap-2 min-w-0">
                    <ListVideo className="h-4 w-4 text-[#E50914] shrink-0" />
                    <span className="truncate text-sm font-bold text-white">{list.name}</span>
                  </div>
                  <span className="inline-flex items-center gap-1 text-xs text-[#9E9EA7] tabular-nums shrink-0">
                    <Star className="h-3 w-3 text-[#E50914]" />
                    {list.likes}
                  </span>
                </div>
                {list.description && <p className="text-xs text-[#9E9EA7] line-clamp-2">{list.description}</p>}
                <div className="text-xs text-[#6E717E] tabular-nums">
                  {list.item_count} titles{list.user_name ? ` · by ${list.user_name}` : ''}
                </div>
              </button>
            ))}
          </div>
          {hasMore && (
            <div className="flex justify-center pt-4">
              <button
                type="button"
                disabled={loading}
                onClick={() => runSearch(page + 1, true)}
                className="px-6 py-2.5 rounded-xl bg-[#1C1D24] border border-[#30323E] text-sm font-semibold text-white hover:bg-[#252730] cursor-pointer"
              >
                {loading ? 'Loading…' : 'Load More Lists'}
              </button>
            </div>
          )}
        </>
      )}
    </div>
  );
}
