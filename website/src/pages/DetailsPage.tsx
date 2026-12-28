import { memo, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useLocation, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import {
  ArrowLeft,
  Calendar,
  Check,
  CheckCircle2,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Clock,
  Loader2,
  Play,
  Plus,
  Star,
  User,
  X,
} from 'lucide-react';
import { tmdbSize } from '../lib/tmdbImage';
import type {
  AdditionalMovieDetails,
  EpisodeProgressRecord,
  MediaLibraryItem,
  MediaType,
  MovieSummary,
  TvEpisodeSummary,
  TvSeasonResponse,
} from '../types';
import { apiClient } from '../lib/apiClient';
import { cacheMovieSummary, getCachedMovieSummary } from '../lib/movieCache';
import { storage, toMovieSummary } from '../lib/storage';
import { LaneScrollArrows } from '../components/LaneScrollArrows';
import { MobileFilterSheet } from '../components/MobileFilterSheet';

function formatRuntime(mins: number): string {
  if (!mins || mins <= 0) return '';
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  if (h > 0 && m > 0) return `${h}h ${m}m`;
  if (h > 0) return `${h}h`;
  return `${m}m`;
}

export function DetailsPage() {
  const { mediaType = 'movie', tmdbId: tmdbIdParam = '' } = useParams<{ mediaType: MediaType; tmdbId: string }>();
  const tmdbId = Number(tmdbIdParam);
  const location = useLocation();
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();

  const routeState = location.state as { movie?: MovieSummary; season?: number; episode?: number } | null;
  const stateMovie = routeState?.movie;
  const requestedSeason = useMemo(() => {
    const raw = routeState?.season ?? searchParams.get('season');
    if (raw === null || raw === undefined || raw === '') return undefined;
    const n = Number(raw);
    return Number.isInteger(n) && n >= 0 ? n : undefined;
  }, [routeState?.season, searchParams]);
  const requestedEpisode = useMemo(() => {
    const raw = routeState?.episode ?? searchParams.get('episode');
    if (raw === null || raw === undefined || raw === '') return undefined;
    const n = Number(raw);
    return Number.isInteger(n) && n > 0 ? n : undefined;
  }, [routeState?.episode, searchParams]);
  const [movie, setMovie] = useState<MovieSummary | null>(() => {
    if (stateMovie) {
      cacheMovieSummary(stateMovie);
      return stateMovie;
    }
    return getCachedMovieSummary(mediaType as MediaType, tmdbIdParam);
  });

  const [details, setDetails] = useState<AdditionalMovieDetails | null>(null);
  const [libraryItem, setLibraryItem] = useState<MediaLibraryItem | undefined>();
  const [episodeProgress, setEpisodeProgress] = useState<Record<string, EpisodeProgressRecord>>({});
  const [isInWatchlist, setIsInWatchlist] = useState(false);
  const [selectedSeasonNum, setSelectedSeasonNum] = useState(1);
  const [loadedSeason, setLoadedSeason] = useState<TvSeasonResponse | null>(null);
  const [episodeChunkIdx, setEpisodeChunkIdx] = useState(0);
  const [loadingSeason, setLoadingSeason] = useState(false);
  const [seasonSheetOpen, setSeasonSheetOpen] = useState(false);
  const [synopsisExpanded, setSynopsisExpanded] = useState(false);
  const [posterExpanded, setPosterExpanded] = useState(false);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!posterExpanded) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setPosterExpanded(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [posterExpanded]);

  const isTv = mediaType === 'tv';

  const refreshLocalState = useCallback(
    async (target: MovieSummary | null): Promise<MediaLibraryItem | undefined> => {
      const imdbId = target?.imdb_id || '';
      const [inWl, libItem, epMap] = await Promise.all([
        storage.isWatchlisted(imdbId, tmdbId, mediaType as MediaType),
        storage.getLibraryItem(imdbId, tmdbId, mediaType as MediaType),
        isTv ? storage.getShowEpisodeProgressMap(imdbId, tmdbId) : Promise.resolve({}),
      ]);
      setIsInWatchlist(inWl);
      setLibraryItem(libItem);
      setEpisodeProgress(epMap);
      if (!target && libItem) setMovie(toMovieSummary(libItem));
      return libItem;
    },
    [tmdbId, mediaType, isTv],
  );

  const CHUNK_SIZE = 24;

  const loadSeason = useCallback(
    async (seasonNum: number, baseMovie: MovieSummary | null, focusEpisode?: number) => {
      if (!tmdbId || Number.isNaN(tmdbId)) return;
      setSelectedSeasonNum(seasonNum);
      setEpisodeChunkIdx(0);
      setLoadingSeason(true);
      try {
        const season = await apiClient.getTvSeason(tmdbId, seasonNum);
        setLoadedSeason(season);
        if (focusEpisode !== undefined) {
          const epIdx = season.episodes.findIndex((e) => e.episode_number === focusEpisode);
          if (epIdx >= 0) setEpisodeChunkIdx(Math.floor(epIdx / CHUNK_SIZE));
        }
        if (baseMovie) {
          storage
            .syncSeriesMetadata(baseMovie, { loadedSeason: season })
            .then(() => refreshLocalState(baseMovie))
            .catch(() => {});
        }
      } finally {
        setLoadingSeason(false);
      }
    },
    [tmdbId, refreshLocalState],
  );

  useEffect(() => {
    let active = true;
    async function init() {
      setLoading(true);
      setDetails(null);
      setLoadedSeason(null);
      setEpisodeChunkIdx(0);
      window.scrollTo(0, 0);
      let currentMovie = stateMovie || getCachedMovieSummary(mediaType as MediaType, tmdbIdParam);
      if (currentMovie && active) {
        cacheMovieSummary(currentMovie);
        setMovie(currentMovie);
      }

      try {
        const [extra, lib] = await Promise.all([
          apiClient.getMovieDetails(mediaType as MediaType, tmdbId),
          refreshLocalState(currentMovie),
        ]);
        if (!active) return;
        if (!currentMovie && lib) {
          currentMovie = toMovieSummary(lib);
          cacheMovieSummary(currentMovie);
          setMovie(currentMovie);
        }
        setDetails(extra);
        if (currentMovie && isTv) {
          storage
            .syncSeriesMetadata(currentMovie, {
              seasons: extra.seasons,
              seriesStatus: extra.status,
              isOngoing: extra.is_ongoing,
            })
            .catch(() => {});
        }

        if (isTv && extra.seasons?.length) {
          const hasRequested =
            requestedSeason !== undefined && extra.seasons.some((s) => s.season_number === requestedSeason);
          const preferredSeason = hasRequested
            ? requestedSeason!
            : lib?.libraryState === 'watching' && lib.activeSeason
              ? lib.activeSeason
              : extra.seasons.find((s) => s.season_number > 0)?.season_number ?? extra.seasons[0].season_number;
          loadSeason(
            preferredSeason,
            currentMovie,
            hasRequested && preferredSeason === requestedSeason ? requestedEpisode : undefined,
          );
        }
      } finally {
        if (active) setLoading(false);
      }
    }
    init();
    return () => {
      active = false;
    };
  }, [mediaType, tmdbId, tmdbIdParam, stateMovie, requestedSeason, requestedEpisode, isTv, refreshLocalState, loadSeason]);

  function resolveActiveTvTarget(): { season: number; episode: number } {
    if (requestedSeason !== undefined && selectedSeasonNum === requestedSeason) {
      if (requestedEpisode !== undefined) return { season: requestedSeason, episode: requestedEpisode };
      if (libraryItem?.libraryState === 'watching' && libraryItem.activeSeason === requestedSeason && libraryItem.activeEpisode) {
        return { season: requestedSeason, episode: libraryItem.activeEpisode };
      }
      return { season: requestedSeason, episode: 1 };
    }
    if (libraryItem?.libraryState === 'watching' && libraryItem.activeSeason && libraryItem.activeEpisode) {
      return { season: libraryItem.activeSeason, episode: libraryItem.activeEpisode };
    }
    const first = details?.seasons?.find((s) => s.season_number > 0);
    return { season: first?.season_number || 1, episode: 1 };
  }

  const launchPlayer = useCallback(
    async (opts?: { season?: number; episode?: number }) => {
      if (!movie) return;
      cacheMovieSummary(movie);
      let initialPositionSec = 0;

      if (isTv && opts?.season && opts?.episode) {
        const epRec = await storage.getEpisodeProgress(movie.imdb_id, opts.season, opts.episode, movie.tmdb_id);
        if (epRec && !epRec.isCompleted && epRec.positionMs >= 10000) {
          initialPositionSec = Math.floor(epRec.positionMs / 1000);
        }
      } else if (!isTv && libraryItem?.libraryState === 'watching' && libraryItem.activePositionMs >= 10000) {
        initialPositionSec = Math.floor(libraryItem.activePositionMs / 1000);
      }

      const matchedEp =
        isTv && opts?.season && opts?.episode && loadedSeason?.season_number === opts.season
          ? loadedSeason.episodes.find((e) => e.episode_number === opts.episode)
          : undefined;

      navigate(`/play/${mediaType}/${movie.imdb_id || movie.tmdb_id}`, {
        state: {
          movie,
          season: opts?.season,
          episode: opts?.episode,
          absoluteEpisode: matchedEp?.absolute_episode,
          tvdbSeason: matchedEp?.tvdb_season,
          tvdbEpisode: matchedEp?.tvdb_episode,
          initialPositionSec,
          seasons: details?.seasons,
          seriesStatus: details?.status,
          isOngoing: details?.is_ongoing,
        },
      });
    },
    [movie, isTv, libraryItem, mediaType, details, loadedSeason, navigate],
  );

  const launchEpisode = useCallback(
    (seasonNum: number, epNum: number) => {
      void launchPlayer({ season: seasonNum, episode: epNum });
    },
    [launchPlayer],
  );

  async function handleToggleWatchlist() {
    if (!movie) return;
    const next = await storage.toggleWatchlist(movie);
    setIsInWatchlist(next);
  }

  const isMarkedWatched = isTv
    ? libraryItem?.libraryState === 'completed' || libraryItem?.libraryState === 'caught_up'
    : libraryItem?.libraryState === 'completed';

  async function handleToggleMediaWatched() {
    if (!movie) return;
    await storage.setMediaWatched(movie, {
      watched: !isMarkedWatched,
      seasons: details?.seasons,
      seriesStatus: details?.status,
      isOngoing: details?.is_ongoing,
    });
    await refreshLocalState(movie);
  }

  const handleToggleEpisodeWatched = useCallback(
    async (ep: TvEpisodeSummary, watched: boolean) => {
      if (!movie) return;
      await storage.setEpisodeWatched(movie, {
        season: selectedSeasonNum,
        episode: ep.episode_number,
        watched: !watched,
        seasons: details?.seasons,
        seriesStatus: details?.status,
        isOngoing: details?.is_ongoing,
        durationMs: ep.runtime ? ep.runtime * 60000 : undefined,
      });
      if (!watched && loadedSeason && !libraryItem?.releasedEpisodes?.[selectedSeasonNum]?.length) {
        await storage.syncSeriesMetadata(movie, {
          seasons: details?.seasons,
          seriesStatus: details?.status,
          isOngoing: details?.is_ongoing,
          loadedSeason,
        });
      }
      await refreshLocalState(movie);
    },
    [movie, selectedSeasonNum, details, loadedSeason, libraryItem, refreshLocalState],
  );

  const episodeChunks = useMemo(() => {
    const eps = loadedSeason?.episodes || [];
    if (eps.length <= CHUNK_SIZE) return [eps];
    const chunks: TvEpisodeSummary[][] = [];
    for (let i = 0; i < eps.length; i += CHUNK_SIZE) {
      chunks.push(eps.slice(i, i + CHUNK_SIZE));
    }
    return chunks;
  }, [loadedSeason]);

  function primaryPlayLabel(): string {
    if (!isTv) {
      if (libraryItem?.libraryState === 'watching' && (libraryItem.activePositionMs || 0) >= 10000) {
        return 'Resume';
      }
      return 'Play Now';
    }
    const t = resolveActiveTvTarget();
    if (requestedSeason !== undefined && selectedSeasonNum === requestedSeason) {
      if (libraryItem?.libraryState === 'watching' && libraryItem.activeSeason === t.season && libraryItem.activeEpisode === t.episode) {
        return (libraryItem.activePositionMs || 0) >= 10000
          ? `Resume S${t.season} E${t.episode}`
          : `Up Next S${t.season} E${t.episode}`;
      }
      return `Play S${t.season} E${t.episode}`;
    }
    if (libraryItem?.libraryState === 'watching' && libraryItem.activeSeason) {
      return (libraryItem.activePositionMs || 0) >= 10000
        ? `Resume S${t.season} E${t.episode}`
        : `Up Next S${t.season} E${t.episode}`;
    }
    return `Play S${t.season} E${t.episode}`;
  }

  if (!movie && loading) {
    return (
      <div className="px-4 sm:px-7 py-8 space-y-6 animate-pulse">
        <div className="h-[340px] rounded-2xl bg-[#131418]" />
        <div className="h-32 rounded-2xl bg-[#131418]" />
      </div>
    );
  }

  if (!movie) {
    return (
      <div className="px-6 py-16 text-center space-y-4">
        <h1 className="text-xl font-bold text-white">Title details unavailable</h1>
        <p className="text-sm text-[#9E9EA7]">Open this title from Home or Search to load full metadata.</p>
        <button
          type="button"
          onClick={() => navigate('/')}
          className="px-4 py-2 rounded-lg bg-[#E50914] text-sm font-semibold text-white cursor-pointer"
        >
          Back to Home
        </button>
      </div>
    );
  }

  const activeTarget = resolveActiveTvTarget();
  const seasons = details?.seasons || [];
  const currentSeasonIdx = seasons.findIndex((s) => s.season_number === selectedSeasonNum);
  const seasonReleased = loadedSeason?.episodes.filter((e) => e.is_released) || [];
  const allSeasonWatched =
    seasonReleased.length > 0 &&
    seasonReleased.every((e) => episodeProgress[`${loadedSeason?.season_number}:${e.episode_number}`]?.isCompleted);

  async function handleToggleSeasonWatched() {
    if (!movie || !loadedSeason) return;
    const released = loadedSeason.episodes.filter((e) => e.is_released);
    if (!released.length) return;
    const allWatched = released.every((e) => episodeProgress[`${loadedSeason.season_number}:${e.episode_number}`]?.isCompleted);
    await storage.setSeasonWatched(movie, {
      season: loadedSeason,
      watched: !allWatched,
      seasons: details?.seasons,
      seriesStatus: details?.status,
      isOngoing: details?.is_ongoing,
    });
    await refreshLocalState(movie);
  }

  const visibleEpisodes = episodeChunks[episodeChunkIdx] || episodeChunks[0] || [];
  const castMembers = details?.cast || [];
  const castScrollerRef = useRef<HTMLDivElement>(null);

  function renderCastStrip(spacedTopBorder = false) {
    if (!castMembers.length) return null;
    return (
      <section className={spacedTopBorder ? 'border-t border-white/10 pt-5 space-y-3' : 'space-y-3'}>
        <div className="flex items-center justify-between gap-4">
          <div className="text-base font-bold text-[#E0E0E6]">Cast</div>
          <div className="flex items-center gap-2">
            <LaneScrollArrows scrollerRef={castScrollerRef} label="Cast" />
          </div>
        </div>
        <div
          ref={castScrollerRef}
          data-silk-platform=""
          className="flex gap-4 sm:gap-5 overflow-x-auto pb-1 hide-scrollbar snap-x snap-mandatory"
        >
          {castMembers.map((member) => (
            <button
              key={`${member.tmdb_id}-${member.character}`}
              type="button"
              onClick={() =>
                navigate(`/actor/${member.tmdb_id}`, {
                  state: {
                    actor: {
                      tmdb_id: member.tmdb_id,
                      name: member.name,
                      biography: '',
                      profile_path: member.profile_path,
                    },
                  },
                })
              }
              className="w-20 shrink-0 snap-start text-left group cursor-pointer active:scale-[0.97] transition-transform"
            >
              <div data-silk-platform="" className="h-24 w-20 overflow-hidden rounded-lg bg-[#131418] border border-[#1C1D24] group-hover:border-[#30323E] flex items-center justify-center">
                {member.profile_path ? (
                  <img src={member.profile_path} alt={member.name} loading="lazy" decoding="async" className="h-full w-full object-cover" />
                ) : (
                  <User className="h-5 w-5 text-[#6E717E]" />
                )}
              </div>
              <div className="mt-1.5 truncate text-[11px] font-semibold text-white">{member.name}</div>
              <div className="truncate text-[11px] text-[#9E9EA7]">{member.character}</div>
            </button>
          ))}
        </div>
      </section>
    );
  }

  return (
    <div className={isTv ? 'pb-10 sm:pb-14' : ''}>
      <div
        className={`relative flex flex-col justify-between overflow-hidden ${
          isTv
            ? 'min-h-[260px] sm:min-h-[400px] md:min-h-[440px] border-b border-[#1C1D24]'
            : 'md:min-h-dvh'
        }`}
      >
        {movie.backdrop_path && (
          <img
            src={movie.backdrop_path}
            alt={movie.title}
            fetchPriority="high"
            decoding="async"
            data-silk-protect=""
            className="absolute inset-x-0 top-0 h-72 w-full sm:inset-0 sm:h-full object-cover object-center"
          />
        )}
        <div className="pointer-events-none absolute inset-x-0 top-0 h-72 sm:inset-0 sm:h-full bg-gradient-to-t from-[#07080B] via-[#07080B]/70 to-[#07080B]/25" />
        <div className="pointer-events-none absolute inset-x-0 top-0 h-72 sm:inset-0 sm:h-full bg-gradient-to-r from-[#07080B]/85 via-[#07080B]/40 to-transparent" />

        <div className="relative z-10 px-3.5 sm:px-9 pt-4 sm:pt-6">
          <button
            type="button"
            onClick={() => navigate(-1)}
            className="inline-flex min-h-[40px] sm:min-h-[44px] items-center gap-2 rounded-xl bg-[#131418]/90 border border-[#252730] px-3.5 sm:px-4 py-2 text-xs sm:text-sm font-semibold text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white active:scale-[0.97] cursor-pointer"
          >
            <ArrowLeft className="h-4 w-4" />
            <span>Back</span>
          </button>
        </div>

        <div className={`relative z-10 px-3.5 sm:px-9 pb-6 sm:pb-8 pt-4 sm:pt-10 flex flex-col ${isTv ? 'gap-5 sm:gap-6' : 'gap-6 sm:gap-7'}`}>
          <div
            className={`grid gap-x-4 gap-y-3.5 sm:gap-x-7 sm:gap-y-2.5 items-end ${
              movie.poster_path ? 'grid-cols-1 sm:grid-cols-[192px_minmax(0,1fr)]' : 'grid-cols-1'
            }`}
          >
            {movie.poster_path && (
              <div
                onClick={() => setPosterExpanded(true)}
                className="w-36 mx-auto sm:mx-0 sm:w-48 sm:row-span-2 aspect-[2/3] rounded-2xl overflow-hidden border border-[#30323E] shadow-[0_12px_28px_rgba(0,0,0,0.85)] shrink-0 self-end cursor-zoom-in transition-transform duration-150 hover:scale-[1.02] active:scale-[0.98]"
              >
                <img
                  src={tmdbSize(movie.poster_path, 'w342')}
                  alt={movie.title}
                  className="h-full w-full object-cover"
                />
              </div>
            )}

            <div className="min-w-0 space-y-2 sm:space-y-3 text-center sm:text-left self-end">
              <h1 className="text-2xl sm:text-4xl lg:text-5xl font-extrabold tracking-tight text-white leading-[1.08]">
                {movie.title}
              </h1>

              <div className="flex flex-wrap items-center justify-center sm:justify-start gap-x-3 gap-y-1 text-xs sm:text-base text-[#E0E0E6] tabular-nums">
                {movie.rating_score > 0 && (
                  <span className="inline-flex items-center gap-1 font-bold text-white">
                    <Star className="h-3.5 w-3.5 sm:h-4 sm:w-4 text-[#E50914] fill-[#E50914]" />
                    <span>{movie.rating_score.toFixed(1)}</span>
                    {movie.vote_count > 0 && (
                      <span className="font-normal text-[11px] sm:text-sm text-[#9E9EA7]">
                        ({movie.vote_count.toLocaleString()} votes)
                      </span>
                    )}
                  </span>
                )}
                {movie.release_date && (
                  <span className="inline-flex items-center gap-1">
                    <Calendar className="h-3.5 w-3.5 sm:h-4 sm:w-4 text-[#9E9EA7]" />
                    {movie.release_date.slice(0, 4)}
                  </span>
                )}
                {movie.runtime > 0 && (
                  <span className="inline-flex items-center gap-1">
                    <Clock className="h-3.5 w-3.5 sm:h-4 sm:w-4 text-[#9E9EA7]" />
                    {formatRuntime(movie.runtime)}
                  </span>
                )}
                {movie.original_language && (
                  <span className="uppercase text-[11px] sm:text-xs font-semibold text-[#9E9EA7]">
                    {movie.original_language}
                  </span>
                )}
                {isTv && details?.status && (
                  <span className="rounded-md bg-[#1C1D24] border border-[#30323E] px-2 py-0.5 text-[11px] sm:text-xs font-semibold">
                    {details.is_ongoing ? 'Ongoing' : details.status}
                  </span>
                )}
              </div>
            </div>

            <div className={`${movie.poster_path ? 'sm:col-start-2' : ''} space-y-3 sm:space-y-2.5 max-w-3xl`}>
              {movie.genres.length > 0 && (
                <div className="flex flex-nowrap overflow-x-auto hide-scrollbar sm:flex-wrap gap-1.5 sm:gap-2">
                  {movie.genres.map((g) => (
                    <span
                      key={g.slug}
                      className="shrink-0 whitespace-nowrap rounded-md bg-[#131418]/90 border border-[#252730] px-2.5 py-1 text-xs font-medium text-[#E0E0E6]"
                    >
                      {g.name}
                    </span>
                  ))}
                </div>
              )}

              {movie.overview && (
                <div>
                  <p
                    className={`text-[13px] sm:text-[15px] leading-relaxed sm:leading-normal text-[#E0E0E6] max-w-[68ch] ${
                      synopsisExpanded ? '' : 'line-clamp-3'
                    }`}
                  >
                    {movie.overview}
                  </p>
                  {movie.overview.length > 130 && (
                    <button
                      type="button"
                      onClick={() => setSynopsisExpanded((v) => !v)}
                      className="mt-1 text-xs font-semibold text-[#9E9EA7] hover:text-white cursor-pointer"
                    >
                      {synopsisExpanded ? 'Show less' : 'Read more'}
                    </button>
                  )}
                </div>
              )}

              <div className="grid grid-cols-2 sm:flex sm:flex-wrap items-center gap-2.5 sm:gap-3 pt-1">
                {(() => {
                  const isPlayLocked = isTv && ((loading && !details) || loadingSeason);
                  const playLabel = isPlayLocked
                    ? loading && !details
                      ? 'Loading seasons…'
                      : 'Loading episodes…'
                    : primaryPlayLabel();
                  return (
                    <button
                      type="button"
                      disabled={isPlayLocked}
                      onClick={() => launchPlayer(isTv ? activeTarget : undefined)}
                      className={`col-span-2 sm:col-span-1 inline-flex min-h-[44px] items-center justify-center gap-2 rounded-xl px-6 py-3 text-sm sm:text-base font-bold text-white ${
                        isPlayLocked
                          ? 'bg-[#E50914]/50 text-white/80 cursor-wait'
                          : 'bg-[#E50914] hover:bg-[#FF3B30] active:scale-[0.98] cursor-pointer'
                      }`}
                    >
                      {isPlayLocked ? (
                        <Loader2 className="h-4 w-4 animate-spin" />
                      ) : (
                        <Play className="h-4 w-4 fill-current" />
                      )}
                      <span>{playLabel}</span>
                    </button>
                  );
                })()}

                <button
                  type="button"
                  onClick={handleToggleWatchlist}
                  className="inline-flex min-h-[44px] items-center justify-center gap-2 rounded-xl bg-[#131418]/90 border border-[#252730] px-4 sm:px-5 py-2.5 sm:py-3 text-xs sm:text-sm font-semibold text-white hover:bg-[#1C1D24] active:scale-[0.98] cursor-pointer"
                >
                  {isInWatchlist ? <Check className="h-4 w-4 text-[#E50914]" /> : <Plus className="h-4 w-4" />}
                  <span>{isInWatchlist ? 'In Watchlist' : 'Watchlist'}</span>
                </button>

                <button
                  type="button"
                  onClick={handleToggleMediaWatched}
                  className="inline-flex min-h-[44px] items-center justify-center gap-2 rounded-xl bg-[#131418]/90 border border-[#252730] px-4 sm:px-5 py-2.5 sm:py-3 text-xs sm:text-sm font-semibold text-white hover:bg-[#1C1D24] active:scale-[0.98] cursor-pointer"
                >
                  <CheckCircle2 className={`h-4 w-4 ${isMarkedWatched ? 'text-[#E50914]' : 'text-[#9E9EA7]'}`} />
                  <span>{isMarkedWatched ? 'Watched' : 'Mark Watched'}</span>
                </button>
              </div>
            </div>
          </div>

          {!isTv && renderCastStrip(true)}
        </div>
      </div>

      {isTv && (
        <div className="px-3.5 sm:px-9 pt-6 sm:pt-8 space-y-8 sm:space-y-10">
        {isTv && loading && !details && (
          <section className="space-y-3.5 sm:space-y-4">
            <div className="flex items-center gap-3">
              <h2 className="text-lg sm:text-xl font-bold text-white">Episodes</h2>
              <span className="text-xs font-medium text-[#9E9EA7]">Loading seasons…</span>
            </div>
            <div className="space-y-3 animate-pulse">
              {Array.from({ length: 3 }).map((_, i) => (
                <div key={i} className="h-20 sm:h-24 rounded-xl bg-[#131418]" />
              ))}
            </div>
          </section>
        )}
        {isTv && seasons.length > 0 && (
          <section className="space-y-3.5 sm:space-y-4">
            <div className="flex items-center justify-between gap-3">
              <div className="flex flex-wrap items-center gap-2.5 sm:gap-3 min-w-0">
                <h2 className="text-lg sm:text-xl font-bold text-white">Episodes</h2>
                {seasons.length === 1 && (
                  <span className="text-xs font-semibold text-[#9E9EA7] tabular-nums">
                    {seasons[0].name || 'Season 1'} · {seasons[0].episode_count} eps
                  </span>
                )}
                {seasons.length > 4 && (
                  <div className="hidden md:flex items-center gap-1.5">
                    <button
                      type="button"
                      disabled={currentSeasonIdx <= 0}
                      aria-label="Previous season"
                      onClick={() => loadSeason(seasons[currentSeasonIdx - 1].season_number, movie)}
                      className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-[#131418] border border-[#252730] text-[#E0E0E6] hover:text-white disabled:opacity-35 cursor-pointer"
                    >
                      <ChevronLeft className="h-4 w-4" />
                    </button>
                    <select
                      aria-label="Select season"
                      value={selectedSeasonNum}
                      onChange={(e) => loadSeason(Number(e.target.value), movie)}
                      className="h-9 max-w-xs rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm font-semibold text-white"
                    >
                      {seasons.map((s) => (
                        <option key={s.season_number} value={s.season_number}>
                          {s.season_number}. {s.name || `Season ${s.season_number}`} ({s.episode_count} eps)
                        </option>
                      ))}
                    </select>
                    <button
                      type="button"
                      disabled={currentSeasonIdx < 0 || currentSeasonIdx >= seasons.length - 1}
                      aria-label="Next season"
                      onClick={() => loadSeason(seasons[currentSeasonIdx + 1].season_number, movie)}
                      className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-[#131418] border border-[#252730] text-[#E0E0E6] hover:text-white disabled:opacity-35 cursor-pointer"
                    >
                      <ChevronRight className="h-4 w-4" />
                    </button>
                  </div>
                )}
              </div>

              {loadedSeason && seasonReleased.length > 0 && (
                <button
                  type="button"
                  onClick={handleToggleSeasonWatched}
                  className="inline-flex min-h-[38px] sm:min-h-0 shrink-0 items-center gap-1.5 rounded-lg bg-[#131418] border border-[#252730] px-3 py-1.5 text-xs font-semibold text-[#E0E0E6] hover:text-white active:scale-[0.97] cursor-pointer"
                >
                  <Check className={`h-3.5 w-3.5 ${allSeasonWatched ? 'text-[#E50914]' : ''}`} />
                  <span className="sm:hidden">{allSeasonWatched ? 'Unmark' : 'Mark Season'}</span>
                  <span className="hidden sm:inline">{allSeasonWatched ? 'Unmark Season' : 'Mark Season Watched'}</span>
                </button>
              )}
            </div>

            {seasons.length > 4 && (
              <>
                <div className="flex md:hidden items-center gap-2">
                  <button
                    type="button"
                    disabled={currentSeasonIdx <= 0}
                    aria-label="Previous season"
                    onClick={() => loadSeason(seasons[currentSeasonIdx - 1].season_number, movie)}
                    className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#252730] text-[#E0E0E6] disabled:opacity-35 active:scale-[0.95] cursor-pointer"
                  >
                    <ChevronLeft className="h-4 w-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setSeasonSheetOpen(true)}
                    className="flex h-11 flex-1 min-w-0 items-center justify-between gap-2 rounded-xl bg-[#131418] border border-[#252730] px-3.5 text-sm font-semibold text-white active:scale-[0.99] cursor-pointer"
                  >
                    <span className="truncate">
                      {seasons[currentSeasonIdx]?.name || `Season ${selectedSeasonNum}`}
                    </span>
                    <span className="inline-flex items-center gap-1 text-xs text-[#9E9EA7] tabular-nums shrink-0">
                      {seasons[currentSeasonIdx]?.episode_count ? `${seasons[currentSeasonIdx].episode_count} eps` : ''}
                      <ChevronDown className="h-4 w-4 text-[#E0E0E6]" />
                    </span>
                  </button>
                  <button
                    type="button"
                    disabled={currentSeasonIdx < 0 || currentSeasonIdx >= seasons.length - 1}
                    aria-label="Next season"
                    onClick={() => loadSeason(seasons[currentSeasonIdx + 1].season_number, movie)}
                    className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#252730] text-[#E0E0E6] disabled:opacity-35 active:scale-[0.95] cursor-pointer"
                  >
                    <ChevronRight className="h-4 w-4" />
                  </button>
                </div>

                <MobileFilterSheet
                  open={seasonSheetOpen}
                  onClose={() => setSeasonSheetOpen(false)}
                  title="Select Season"
                  hideFooter
                >
                  <div className="space-y-2">
                    {seasons.map((s) => {
                      const active = s.season_number === selectedSeasonNum;
                      return (
                        <button
                          key={s.season_number}
                          type="button"
                          onClick={() => {
                            setSeasonSheetOpen(false);
                            loadSeason(s.season_number, movie);
                          }}
                          className={`w-full min-h-[48px] rounded-xl border px-4 py-3 flex items-center justify-between gap-3 text-left active:scale-[0.99] cursor-pointer ${
                            active
                              ? 'bg-[#E50914]/15 border-[#E50914] text-white'
                              : 'bg-[#131418] border-[#1C1D24] text-[#E0E0E6]'
                          }`}
                        >
                          <span className="truncate text-sm font-semibold">
                            {s.season_number}. {s.name || `Season ${s.season_number}`}
                          </span>
                          <span className="inline-flex items-center gap-2 text-xs text-[#9E9EA7] tabular-nums shrink-0">
                            {s.episode_count} eps
                            {active && <Check className="h-4 w-4 text-[#E50914]" />}
                          </span>
                        </button>
                      );
                    })}
                  </div>
                </MobileFilterSheet>
              </>
            )}

            {seasons.length >= 2 && seasons.length <= 4 && (
              <div className="flex flex-nowrap overflow-x-auto hide-scrollbar sm:flex-wrap gap-2 -mx-3.5 px-3.5 sm:mx-0 sm:px-0">
                {seasons.map((s) => {
                  const active = s.season_number === selectedSeasonNum;
                  return (
                    <button
                      key={s.season_number}
                      type="button"
                      onClick={() => loadSeason(s.season_number, movie)}
                      className={`min-h-[40px] sm:min-h-0 shrink-0 whitespace-nowrap px-3.5 py-2 rounded-lg text-sm font-semibold transition-colors cursor-pointer ${
                        active
                          ? 'bg-[#E50914] text-white'
                          : 'bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white'
                      }`}
                    >
                      {s.name || `Season ${s.season_number}`}
                    </button>
                  );
                })}
              </div>
            )}

            {episodeChunks.length > 1 && !loadingSeason && (
              <div className="flex flex-nowrap overflow-x-auto hide-scrollbar sm:flex-wrap items-center gap-1.5 -mx-3.5 px-3.5 sm:mx-0 sm:px-0">
                {episodeChunks.map((chunk, idx) => {
                  const first = chunk[0]?.episode_number ?? idx * CHUNK_SIZE + 1;
                  const last = chunk[chunk.length - 1]?.episode_number ?? first;
                  const active = idx === episodeChunkIdx;
                  return (
                    <button
                      key={first}
                      type="button"
                      onClick={() => setEpisodeChunkIdx(idx)}
                      className={`min-h-[36px] sm:min-h-0 shrink-0 whitespace-nowrap px-3 py-1 rounded-md text-xs font-semibold tabular-nums cursor-pointer ${
                        active
                          ? 'bg-[#1C1D24] border border-[#E50914] text-white'
                          : 'bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white'
                      }`}
                    >
                      {first}–{last}
                    </button>
                  );
                })}
              </div>
            )}

            {loadingSeason ? (
              <div className="space-y-3 animate-pulse">
                {Array.from({ length: 4 }).map((_, i) => (
                  <div key={i} className="h-20 sm:h-24 rounded-xl bg-[#131418]" />
                ))}
              </div>
            ) : loadedSeason ? (
              <div className="grid grid-cols-1 md:grid-cols-2 gap-2.5 sm:gap-3">
                {visibleEpisodes.map((ep) => {
                  const prog = episodeProgress[`${selectedSeasonNum}:${ep.episode_number}`];
                  const watched = Boolean(prog?.isCompleted);
                  const ratio = !watched && prog && prog.durationMs > 0 ? prog.positionMs / prog.durationMs : 0;
                  const highlighted = requestedEpisode !== undefined && selectedSeasonNum === requestedSeason && ep.episode_number === requestedEpisode;
                  return (
                    <EpisodeRow
                      key={ep.episode_number}
                      ep={ep}
                      seasonNumber={selectedSeasonNum}
                      watched={watched}
                      ratio={ratio}
                      highlighted={highlighted}
                      onPlay={launchEpisode}
                      onToggleWatched={handleToggleEpisodeWatched}
                    />
                  );
                })}
              </div>
            ) : null}
          </section>
        )}

        {renderCastStrip(false)}
        </div>
      )}

      {posterExpanded && movie.poster_path && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={`${movie.title} poster`}
          onClick={() => setPosterExpanded(false)}
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/90 p-5 sm:p-8 backdrop-blur-sm animate-[fadeIn_160ms_ease-out]"
        >
          <button
            type="button"
            onClick={() => setPosterExpanded(false)}
            aria-label="Close expanded poster"
            className="fixed top-4 right-4 z-10 flex h-10 w-10 items-center justify-center rounded-full bg-[#1C1D24]/90 text-white border border-[#30323E] hover:bg-[#252730] cursor-pointer"
          >
            <X className="h-5 w-5" />
          </button>
          <img
            src={tmdbSize(movie.poster_path, 'original')}
            alt={movie.title}
            onClick={(e) => e.stopPropagation()}
            className="max-h-[88dvh] max-w-[92vw] w-auto aspect-[2/3] rounded-2xl object-contain border border-[#30323E] shadow-[0_24px_64px_rgba(0,0,0,0.9)]"
          />
        </div>
      )}
    </div>
  );
}

interface EpisodeRowProps {
  ep: TvEpisodeSummary;
  seasonNumber: number;
  watched: boolean;
  ratio: number;
  highlighted?: boolean;
  onPlay: (seasonNumber: number, episodeNumber: number) => void;
  onToggleWatched: (ep: TvEpisodeSummary, watched: boolean) => void;
}

const EpisodeRow = memo(function EpisodeRow({
  ep,
  seasonNumber,
  watched,
  ratio,
  highlighted = false,
  onPlay,
  onToggleWatched,
}: EpisodeRowProps) {
  const rowRef = useRef<HTMLDivElement>(null);
  const scrolledRef = useRef(false);

  useEffect(() => {
    if (!highlighted || scrolledRef.current) return;
    scrolledRef.current = true;
    rowRef.current?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }, [highlighted]);

  return (
    <div
      ref={rowRef}
      className={`relative flex flex-col sm:flex-row sm:items-center gap-2 sm:gap-3 rounded-xl bg-[#131418] ring-1 ring-inset p-2.5 sm:p-3 transition-colors ${
        highlighted
          ? 'ring-[#E50914] shadow-[0_0_0_1px_rgba(229,9,20,0.4)]'
          : 'ring-[#1C1D24] hover:ring-[#30323E]'
      }`}
    >
      <div aria-hidden="true" data-silk-platform="" className="pointer-events-none absolute inset-x-0 bottom-0 h-px" />
      <div className="flex items-center gap-2.5 sm:gap-3 min-w-0 flex-1">
        <button
          type="button"
          disabled={!ep.is_released}
          onClick={() => onPlay(seasonNumber, ep.episode_number)}
          className="relative h-16 w-28 sm:h-20 sm:w-36 shrink-0 overflow-hidden rounded-lg bg-[#0E1015] disabled:opacity-45 cursor-pointer group"
        >
          {ep.still_path ? (
            <img
              src={ep.still_path}
              alt={ep.name}
              width={300}
              height={169}
              loading="lazy"
              decoding="async"
              className="h-full w-full object-cover"
            />
          ) : (
            <div className="h-full w-full flex items-center justify-center text-xs text-[#6E717E]">
              E{ep.episode_number}
            </div>
          )}
          {ep.is_released && (
            <div className="absolute inset-0 bg-black/35 flex items-center justify-center touch-overlay">
              <Play className="h-5 w-5 sm:h-6 sm:w-6 text-white fill-white" />
            </div>
          )}
          {ratio > 0 && (
            <div className="absolute inset-x-0 bottom-0 h-1 bg-[#252730]">
              <div className="h-full bg-[#E50914]" style={{ width: `${Math.round(ratio * 100)}%` }} />
            </div>
          )}
        </button>

        <div
          onClick={() => ep.is_released && onPlay(seasonNumber, ep.episode_number)}
          className={`min-w-0 flex-1 text-left ${ep.is_released ? 'cursor-pointer' : 'cursor-default'}`}
        >
          <div className="flex items-start sm:items-center gap-1.5 sm:gap-2">
            <span className="text-xs font-bold text-[#9E9EA7] tabular-nums shrink-0 mt-0.5 sm:mt-0">
              E{ep.episode_number}
            </span>
            <span className="line-clamp-2 sm:truncate text-[13px] sm:text-sm font-semibold text-white leading-snug">
              {ep.name || `Episode ${ep.episode_number}`}
            </span>
          </div>
          <div className="mt-1 flex items-center gap-2 text-xs text-[#9E9EA7] tabular-nums">
            {ep.runtime ? <span>{ep.runtime}m</span> : null}
            {!ep.is_released && (
              <span className="rounded bg-[#1C1D24] px-1.5 py-0.5 text-[11px] text-amber-400">
                Unreleased {ep.air_date || ''}
              </span>
            )}
          </div>
          {ep.overview && (
            <div className="hidden sm:line-clamp-2 mt-1 text-xs text-[#9E9EA7]">{ep.overview}</div>
          )}
        </div>

        {ep.is_released && (
          <button
            type="button"
            onClick={() => onToggleWatched(ep, watched)}
            title={watched ? 'Mark unwatched' : 'Mark watched'}
            aria-label={watched ? `Unmark episode ${ep.episode_number}` : `Mark episode ${ep.episode_number} watched`}
            className={`flex h-10 w-10 sm:h-9 sm:w-9 shrink-0 items-center justify-center rounded-lg border transition-colors active:scale-[0.95] cursor-pointer ${
              watched
                ? 'bg-[#E50914]/15 border-[#E50914] text-[#E50914]'
                : 'bg-[#1C1D24] border-[#252730] text-[#9E9EA7] hover:text-white'
            }`}
          >
            <Check className="h-4 w-4" />
          </button>
        )}
      </div>

      {ep.overview && (
        <div className="sm:hidden text-xs text-[#9E9EA7] line-clamp-2 leading-relaxed">{ep.overview}</div>
      )}
    </div>
  );
});
