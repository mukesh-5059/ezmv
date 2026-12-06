import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Check, ChevronLeft, ChevronRight, Info, Play, Plus, Star, User } from 'lucide-react';
import type { ActorSummary, DashboardId, DashboardResponse, MediaLibraryItem, MovieSummary } from '../types';
import { apiClient } from '../lib/apiClient';
import { cacheMovieSummary } from '../lib/movieCache';
import { storage, toMovieSummary } from '../lib/storage';
import { MediaCard } from '../components/MediaCard';

interface HomePageProps {
  dashboardId: DashboardId;
}

function formatRemaining(posMs: number, durMs: number): string {
  if (!durMs || durMs <= 0) return 'In progress';
  const leftMin = Math.max(1, Math.round((durMs - posMs) / 60000));
  return `${leftMin}m left`;
}

export function HomePage({ dashboardId }: HomePageProps) {
  const navigate = useNavigate();
  const [dashboard, setDashboard] = useState<DashboardResponse | null>(null);
  const [actors, setActors] = useState<ActorSummary[]>([]);
  const [continueItems, setContinueItems] = useState<MediaLibraryItem[]>([]);
  const [watchedSet, setWatchedSet] = useState<Set<string>>(new Set());
  const [heroWatchlisted, setHeroWatchlisted] = useState(false);
  const [heroIndex, setHeroIndex] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const loadData = useCallback(async () => {
    setLoading(true);
    setError(null);
    setHeroIndex(0);
    try {
      const [dashData, cw, history, curatedActors] = await Promise.all([
        apiClient.getDashboard(dashboardId),
        storage.getContinueWatching(),
        storage.getLibraryHistory(),
        dashboardId === 'tamil' ? apiClient.getCuratedActors().catch(() => []) : Promise.resolve([]),
      ]);
      setDashboard(dashData);
      setContinueItems(cw);
      setActors(curatedActors);
      const completedKeys = new Set(
        history
          .filter((i) => i.libraryState === 'completed' || i.libraryState === 'caught_up')
          .map((i) => `${i.movie.media_type}:${i.movie.tmdb_id || i.movie.imdb_id}`),
      );
      setWatchedSet(completedKeys);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to reach server');
    } finally {
      setLoading(false);
    }
  }, [dashboardId]);

  useEffect(() => {
    loadData();
  }, [loadData]);

  const heroPool = useMemo(() => {
    if (!dashboard) return [];
    if (dashboard.billboard?.length) return dashboard.billboard.slice(0, 6);
    const firstLane = dashboard.lanes[0]?.items || [];
    return firstLane.filter((m) => m.backdrop_path).slice(0, 6);
  }, [dashboard]);

  const activeHero: MovieSummary | undefined = heroPool[heroIndex] || heroPool[0];

  useEffect(() => {
    if (!activeHero) return;
    storage.isWatchlisted(activeHero.imdb_id, activeHero.tmdb_id, activeHero.media_type).then(setHeroWatchlisted);
  }, [activeHero]);

  useEffect(() => {
    if (heroPool.length <= 1) return;
    const timer = setInterval(() => {
      setHeroIndex((i) => (i + 1) % heroPool.length);
    }, 9000);
    return () => clearInterval(timer);
  }, [heroPool.length]);

  const fallbackPicks = useMemo(() => {
    if (!dashboard) return [];
    const heroId = activeHero?.tmdb_id || activeHero?.imdb_id;
    const items = dashboard.lanes.flatMap((l) => l.items);
    const unique: MovieSummary[] = [];
    const seen = new Set<string>();
    for (const m of items) {
      const id = `${m.media_type}:${m.tmdb_id || m.imdb_id}`;
      if ((m.tmdb_id || m.imdb_id) === heroId || seen.has(id)) continue;
      seen.add(id);
      unique.push(m);
      if (unique.length >= 4) break;
    }
    return unique;
  }, [dashboard, activeHero]);

  function openPlayer(movie: MovieSummary, opts?: { season?: number; episode?: number; positionMs?: number }) {
    cacheMovieSummary(movie);
    navigate(`/play/${movie.media_type}/${movie.imdb_id || movie.tmdb_id}`, {
      state: {
        movie,
        season: opts?.season,
        episode: opts?.episode,
        initialPositionSec: opts?.positionMs ? Math.floor(opts.positionMs / 1000) : 0,
      },
    });
  }

  function openDetails(movie: MovieSummary) {
    if (!movie.tmdb_id) return;
    cacheMovieSummary(movie);
    navigate(`/details/${movie.media_type}/${movie.tmdb_id}`, { state: { movie } });
  }

  async function toggleHeroWatchlist() {
    if (!activeHero) return;
    const next = await storage.toggleWatchlist(activeHero);
    setHeroWatchlisted(next);
  }

  if (loading) {
    return (
      <div className="px-4 sm:px-7 py-6 space-y-8 animate-pulse">
        <div className="grid grid-cols-1 lg:grid-cols-[minmax(0,1fr)_350px] xl:grid-cols-[minmax(0,1fr)_380px] gap-5">
          <div className="h-[380px] lg:h-[470px] xl:h-[500px] rounded-2xl bg-[#131418]" />
          <div className="h-[380px] lg:h-[470px] xl:h-[500px] rounded-2xl bg-[#131418]" />
        </div>
        <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-5">
          {Array.from({ length: 6 }).map((_, i) => (
            <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
          ))}
        </div>
      </div>
    );
  }

  if (error || !dashboard) {
    return (
      <div className="px-6 py-16 max-w-lg mx-auto text-center space-y-4">
        <h1 className="text-xl font-bold text-white">Couldn’t load {dashboardId} catalog</h1>
        <p className="text-sm text-[#9E9EA7]">{error || 'Backend request returned empty data.'}</p>
        <div className="flex items-center justify-center gap-3">
          <button
            type="button"
            onClick={loadData}
            className="px-4 py-2 rounded-lg bg-[#E50914] text-sm font-semibold text-white cursor-pointer hover:bg-[#FF3B30]"
          >
            Try Again
          </button>
          <button
            type="button"
            onClick={() => navigate('/settings')}
            className="px-4 py-2 rounded-lg bg-[#1C1D24] border border-[#30323E] text-sm font-semibold text-white cursor-pointer hover:bg-[#252730]"
          >
            Server Settings
          </button>
        </div>
      </div>
    );
  }

  const activeResumeCards = continueItems.slice(0, 4);

  return (
    <div className="px-4 sm:px-7 py-6 space-y-9">
      <section className="grid grid-cols-1 lg:grid-cols-[minmax(0,1fr)_350px] xl:grid-cols-[minmax(0,1fr)_380px] gap-5 items-stretch">
        {activeHero && (
          <div className="relative min-h-[380px] sm:min-h-[430px] lg:min-h-[470px] xl:min-h-[500px] rounded-2xl overflow-hidden bg-[#131418] border border-[#252730] flex flex-col justify-end p-6 sm:p-9">
            {activeHero.backdrop_path && (
              <img
                src={activeHero.backdrop_path}
                alt={activeHero.title}
                className="absolute inset-0 h-full w-full object-cover object-center"
              />
            )}
            <div className="absolute inset-0 bg-gradient-to-t from-[#07080B] via-[#07080B]/70 to-[#07080B]/20" />
            <div className="absolute inset-0 bg-gradient-to-r from-[#07080B]/90 via-[#07080B]/40 to-transparent" />

            <div className="relative z-10 max-w-2xl space-y-3.5">
              <h1 className="text-3xl sm:text-4xl xl:text-5xl font-extrabold tracking-tight text-white leading-[1.06]">
                {activeHero.title}
              </h1>

              <div className="flex flex-wrap items-center gap-2.5 text-xs sm:text-sm text-[#E0E0E6] tabular-nums">
                {activeHero.rating_score > 0 && (
                  <span className="inline-flex items-center gap-1 font-semibold text-white">
                    <Star className="h-3.5 w-3.5 text-[#E50914] fill-[#E50914]" />
                    {activeHero.rating_score.toFixed(1)}
                  </span>
                )}
                {activeHero.release_date && <span>{activeHero.release_date.slice(0, 4)}</span>}
                <span>{activeHero.media_type === 'tv' ? 'Series' : 'Movie'}</span>
                {activeHero.runtime > 0 && <span>{activeHero.runtime}m</span>}
                {activeHero.genres.slice(0, 2).map((g) => (
                  <span key={g.slug} className="rounded-md bg-[#1C1D24]/90 px-2 py-0.5 text-xs text-[#E0E0E6]">
                    {g.name}
                  </span>
                ))}
              </div>

              {activeHero.overview && (
                <p className="text-sm sm:text-base text-[#E0E0E6] line-clamp-3 max-w-[65ch]">{activeHero.overview}</p>
              )}

              <div className="flex flex-wrap items-center gap-3 pt-1">
                <button
                  type="button"
                  onClick={() =>
                    activeHero.media_type === 'tv'
                      ? openPlayer(activeHero, { season: 1, episode: 1 })
                      : openPlayer(activeHero)
                  }
                  className="inline-flex items-center gap-2 rounded-xl bg-[#E50914] px-5 py-2.5 text-sm font-bold text-white transition-colors hover:bg-[#FF3B30] cursor-pointer"
                >
                  <Play className="h-4 w-4 fill-current" />
                  <span>{activeHero.media_type === 'tv' ? 'Play S1 E1' : 'Play Now'}</span>
                </button>

                <button
                  type="button"
                  onClick={toggleHeroWatchlist}
                  className="inline-flex items-center gap-2 rounded-xl bg-[#1C1D24]/90 border border-[#30323E] px-4 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#252730] cursor-pointer"
                >
                  {heroWatchlisted ? <Check className="h-4 w-4 text-[#E50914]" /> : <Plus className="h-4 w-4" />}
                  <span>{heroWatchlisted ? 'In Watchlist' : 'Watchlist'}</span>
                </button>

                <button
                  type="button"
                  onClick={() => openDetails(activeHero)}
                  className="inline-flex items-center gap-1.5 rounded-xl bg-[#131418]/90 border border-[#252730] px-4 py-2.5 text-sm font-semibold text-[#E0E0E6] transition-colors hover:bg-[#1C1D24] hover:text-white cursor-pointer"
                >
                  <Info className="h-4 w-4" />
                  <span>Details</span>
                </button>
              </div>
            </div>

            {heroPool.length > 1 && (
              <div className="relative z-10 mt-5 flex items-center justify-between">
                <div className="flex items-center gap-1.5">
                  {heroPool.map((item, idx) => (
                    <button
                      key={item.imdb_id || idx}
                      type="button"
                      aria-label={`Show featured ${item.title}`}
                      onClick={() => setHeroIndex(idx)}
                      className={`h-1.5 rounded-full transition-all cursor-pointer ${
                        idx === heroIndex ? 'w-6 bg-[#E50914]' : 'w-2 bg-[#6E717E] hover:bg-[#9E9EA7]'
                      }`}
                    />
                  ))}
                </div>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    aria-label="Previous featured title"
                    onClick={() => setHeroIndex((i) => (i - 1 + heroPool.length) % heroPool.length)}
                    className="flex h-8 w-8 items-center justify-center rounded-lg bg-[#131418]/85 border border-[#252730] text-[#E0E0E6] hover:text-white cursor-pointer"
                  >
                    <ChevronLeft className="h-4 w-4" />
                  </button>
                  <button
                    type="button"
                    aria-label="Next featured title"
                    onClick={() => setHeroIndex((i) => (i + 1) % heroPool.length)}
                    className="flex h-8 w-8 items-center justify-center rounded-lg bg-[#131418]/85 border border-[#252730] text-[#E0E0E6] hover:text-white cursor-pointer"
                  >
                    <ChevronRight className="h-4 w-4" />
                  </button>
                </div>
              </div>
            )}
          </div>
        )}

        <div className="rounded-2xl bg-[#131418] border border-[#1C1D24] p-4 sm:p-5 flex flex-col gap-4">
          <div className="flex items-center justify-between">
            <h2 className="text-base font-bold text-white">
              {activeResumeCards.length ? 'Pick Up Watching' : 'New & Popular Picks'}
            </h2>
            {activeResumeCards.length > 0 && (
              <button
                type="button"
                onClick={() => navigate('/library')}
                className="text-xs font-semibold text-[#9E9EA7] hover:text-white cursor-pointer"
              >
                All ({continueItems.length})
              </button>
            )}
          </div>

          <div className="flex flex-col gap-3">
            {activeResumeCards.length > 0
              ? activeResumeCards.map((item) => {
                  const ratio =
                    item.activeDurationMs > 0 ? item.activePositionMs / item.activeDurationMs : 0.05;
                  const summary = toMovieSummary(item);
                  const sub =
                    summary.media_type === 'tv' && item.activeSeason && item.activeEpisode
                      ? `S${item.activeSeason} E${item.activeEpisode} · ${formatRemaining(
                          item.activePositionMs,
                          item.activeDurationMs,
                        )}`
                      : formatRemaining(item.activePositionMs, item.activeDurationMs);
                  return (
                    <div
                      key={item.mediaKey}
                      className="group grid grid-cols-[112px_minmax(0,1fr)_auto] items-center gap-3 rounded-xl bg-[#1C1D24] border border-transparent p-2.5 transition-colors hover:border-[#30323E]"
                    >
                      <button
                        type="button"
                        onClick={() =>
                          openPlayer(summary, {
                            season: item.activeSeason ?? undefined,
                            episode: item.activeEpisode ?? undefined,
                            positionMs: item.activePositionMs,
                          })
                        }
                        className="relative h-16 w-28 overflow-hidden rounded-lg bg-[#0E1015] cursor-pointer"
                      >
                        {(summary.backdrop_path || summary.poster_path) && (
                          <img
                            src={summary.backdrop_path || summary.poster_path}
                            alt={summary.title}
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

                      <button
                        type="button"
                        onClick={() => openDetails(summary)}
                        className="min-w-0 text-left cursor-pointer"
                      >
                        <div className="truncate text-sm font-semibold text-white group-hover:text-[#E0E0E6]">
                          {summary.title}
                        </div>
                        <div className="truncate text-xs text-[#9E9EA7] tabular-nums mt-0.5">{sub}</div>
                      </button>

                      <button
                        type="button"
                        aria-label={`Resume ${summary.title}`}
                        onClick={() =>
                          openPlayer(summary, {
                            season: item.activeSeason ?? undefined,
                            episode: item.activeEpisode ?? undefined,
                            positionMs: item.activePositionMs,
                          })
                        }
                        className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-[#E50914] text-white hover:bg-[#FF3B30] cursor-pointer"
                      >
                        <Play className="h-4 w-4 fill-current" />
                      </button>
                    </div>
                  );
                })
              : fallbackPicks.map((movie) => (
                  <div
                    key={`${movie.media_type}:${movie.tmdb_id || movie.imdb_id}`}
                    className="group grid grid-cols-[112px_minmax(0,1fr)_auto] items-center gap-3 rounded-xl bg-[#1C1D24] border border-transparent p-2.5 transition-colors hover:border-[#30323E]"
                  >
                    <button
                      type="button"
                      onClick={() => openDetails(movie)}
                      className="h-16 w-28 overflow-hidden rounded-lg bg-[#0E1015] cursor-pointer"
                    >
                      {(movie.backdrop_path || movie.poster_path) && (
                        <img
                          src={movie.backdrop_path || movie.poster_path}
                          alt={movie.title}
                          className="h-full w-full object-cover"
                        />
                      )}
                    </button>
                    <button
                      type="button"
                      onClick={() => openDetails(movie)}
                      className="min-w-0 text-left cursor-pointer"
                    >
                      <div className="truncate text-sm font-semibold text-white">{movie.title}</div>
                      <div className="truncate text-xs text-[#9E9EA7] tabular-nums mt-0.5">
                        {[movie.release_date?.slice(0, 4), movie.rating_score > 0 ? `${movie.rating_score.toFixed(1)} ★` : '']
                          .filter(Boolean)
                          .join(' · ')}
                      </div>
                    </button>
                    <button
                      type="button"
                      aria-label={`Play ${movie.title}`}
                      onClick={() =>
                        movie.media_type === 'tv' ? openPlayer(movie, { season: 1, episode: 1 }) : openPlayer(movie)
                      }
                      className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-[#252730] text-white hover:bg-[#E50914] transition-colors cursor-pointer"
                    >
                      <Play className="h-4 w-4 fill-current" />
                    </button>
                  </div>
                ))}
          </div>
        </div>
      </section>

      {dashboard.lanes.map((lane) => (
        <HorizontalLane
          key={lane.id}
          title={lane.title}
          items={lane.items}
          watchedSet={watchedSet}
          onSeeAll={() => navigate(`/lane/${dashboard.id}/${lane.id}`, { state: { title: lane.title } })}
        />
      ))}

      {actors.length > 0 && (
        <section className="space-y-3">
          <h2 className="text-lg font-bold text-white">Popular Stars</h2>
          <div className="flex gap-4 overflow-x-auto pb-2 hide-scrollbar">
            {actors.map((actor) => (
              <button
                key={actor.tmdb_id}
                type="button"
                onClick={() => navigate(`/actor/${actor.tmdb_id}`, { state: { actor } })}
                className="w-28 shrink-0 text-center group cursor-pointer"
              >
                <div className="h-28 w-28 mx-auto rounded-full overflow-hidden bg-[#131418] border border-[#1C1D24] group-hover:border-[#E50914] transition-colors flex items-center justify-center">
                  {actor.profile_path ? (
                    <img src={actor.profile_path} alt={actor.name} loading="lazy" className="h-full w-full object-cover" />
                  ) : (
                    <User className="h-8 w-8 text-[#6E717E]" />
                  )}
                </div>
                <div className="mt-2 truncate text-xs font-semibold text-[#E0E0E6] group-hover:text-white">
                  {actor.name}
                </div>
              </button>
            ))}
          </div>
        </section>
      )}
    </div>
  );
}

interface HorizontalLaneProps {
  title: string;
  items: MovieSummary[];
  watchedSet: Set<string>;
  onSeeAll: () => void;
}

function HorizontalLane({ title, items, watchedSet, onSeeAll }: HorizontalLaneProps) {
  const scrollerRef = useRef<HTMLDivElement>(null);
  if (!items.length) return null;

  function scrollByDir(dir: -1 | 1) {
    const el = scrollerRef.current;
    if (!el) return;
    el.scrollBy({ left: dir * Math.max(400, el.clientWidth * 0.78), behavior: 'smooth' });
  }

  return (
    <section className="space-y-3">
      <div className="flex items-center justify-between gap-4">
        <h2 className="text-lg font-bold text-white">{title}</h2>
        <div className="flex items-center gap-2">
          <button
            type="button"
            aria-label={`Scroll ${title} left`}
            onClick={() => scrollByDir(-1)}
            className="hidden sm:flex h-7 w-7 items-center justify-center rounded-md bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white cursor-pointer"
          >
            <ChevronLeft className="h-4 w-4" />
          </button>
          <button
            type="button"
            aria-label={`Scroll ${title} right`}
            onClick={() => scrollByDir(1)}
            className="hidden sm:flex h-7 w-7 items-center justify-center rounded-md bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white cursor-pointer"
          >
            <ChevronRight className="h-4 w-4" />
          </button>
          <button
            type="button"
            onClick={onSeeAll}
            className="text-xs font-semibold text-[#9E9EA7] hover:text-white cursor-pointer px-2 py-1"
          >
            See All
          </button>
        </div>
      </div>

      <div
        ref={scrollerRef}
        className="grid grid-flow-col auto-cols-[160px] sm:auto-cols-[188px] gap-5 overflow-x-auto pb-2 hide-scrollbar"
      >
        {items.slice(0, 24).map((movie) => (
          <MediaCard
            key={`${movie.media_type}:${movie.tmdb_id || movie.imdb_id}`}
            movie={movie}
            isWatched={watchedSet.has(`${movie.media_type}:${movie.tmdb_id || movie.imdb_id}`)}
          />
        ))}
      </div>
    </section>
  );
}
