import { useCallback, useEffect, useMemo, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import {
  ArrowLeft,
  Calendar,
  Check,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Clock,
  Play,
  Plus,
  Star,
  User,
} from 'lucide-react';
import type {
  AdditionalMovieDetails,
  EpisodeProgressRecord,
  MediaLibraryItem,
  MediaType,
  MovieSummary,
  TvEpisodeSummary,
  TvSeasonResponse,
} from '../types/api';
import { apiClient } from '../lib/apiClient';
import { cacheMovieSummary, getCachedMovieSummary } from '../lib/movieCache';
import { storage, toMovieSummary } from '../lib/storage';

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

  const stateMovie = (location.state as { movie?: MovieSummary } | null)?.movie;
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
  const [loading, setLoading] = useState(true);

  const isTv = mediaType === 'tv';

  const refreshLocalState = useCallback(
    async (target: MovieSummary | null) => {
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
    },
    [tmdbId, mediaType, isTv],
  );

  const loadSeason = useCallback(
    async (seasonNum: number, baseMovie: MovieSummary | null) => {
      if (!tmdbId || Number.isNaN(tmdbId)) return;
      setSelectedSeasonNum(seasonNum);
      setEpisodeChunkIdx(0);
      setLoadingSeason(true);
      try {
        const season = await apiClient.getTvSeason(tmdbId, seasonNum);
        setLoadedSeason(season);
        if (baseMovie) {
          await storage.syncSeriesMetadata(baseMovie, { loadedSeason: season });
          await refreshLocalState(baseMovie);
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
      if (!currentMovie) {
        const lib = await storage.getLibraryItem('', tmdbId, mediaType as MediaType);
        if (lib) currentMovie = toMovieSummary(lib);
      }
      if (currentMovie && active) {
        cacheMovieSummary(currentMovie);
        setMovie(currentMovie);
      }

      try {
        const extra = await apiClient.getMovieDetails(mediaType as MediaType, tmdbId);
        if (!active) return;
        setDetails(extra);
        if (currentMovie && isTv) {
          await storage.syncSeriesMetadata(currentMovie, {
            seasons: extra.seasons,
            seriesStatus: extra.status,
            isOngoing: extra.is_ongoing,
          });
        }
        await refreshLocalState(currentMovie);

        if (isTv && extra.seasons?.length) {
          const lib = await storage.getLibraryItem(currentMovie?.imdb_id || '', tmdbId, 'tv');
          const preferredSeason =
            lib?.libraryState === 'watching' && lib.activeSeason
              ? lib.activeSeason
              : extra.seasons.find((s) => s.season_number > 0)?.season_number || extra.seasons[0].season_number;
          loadSeason(preferredSeason, currentMovie);
        }
      } finally {
        if (active) setLoading(false);
      }
    }
    init();
    return () => {
      active = false;
    };
  }, [mediaType, tmdbId, tmdbIdParam, stateMovie, isTv, refreshLocalState, loadSeason]);

  function resolveActiveTvTarget(): { season: number; episode: number } {
    if (libraryItem?.libraryState === 'watching' && libraryItem.activeSeason && libraryItem.activeEpisode) {
      return { season: libraryItem.activeSeason, episode: libraryItem.activeEpisode };
    }
    const first = details?.seasons?.find((s) => s.season_number > 0);
    return { season: first?.season_number || 1, episode: 1 };
  }

  async function launchPlayer(opts?: { season?: number; episode?: number }) {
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

    navigate(`/play/${mediaType}/${movie.imdb_id || movie.tmdb_id}`, {
      state: {
        movie,
        season: opts?.season,
        episode: opts?.episode,
        initialPositionSec,
        seasons: details?.seasons,
        seriesStatus: details?.status,
        isOngoing: details?.is_ongoing,
      },
    });
  }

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

  async function handleToggleEpisodeWatched(ep: TvEpisodeSummary) {
    if (!movie) return;
    const key = `${selectedSeasonNum}:${ep.episode_number}`;
    const currentlyWatched = Boolean(episodeProgress[key]?.isCompleted);
    await storage.setEpisodeWatched(movie, {
      season: selectedSeasonNum,
      episode: ep.episode_number,
      watched: !currentlyWatched,
      seasons: details?.seasons,
      seriesStatus: details?.status,
      isOngoing: details?.is_ongoing,
      durationMs: ep.runtime ? ep.runtime * 60000 : undefined,
    });
    await refreshLocalState(movie);
  }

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

  function primaryPlayLabel(): string {
    if (!isTv) {
      if (libraryItem?.libraryState === 'watching' && (libraryItem.activePositionMs || 0) >= 10000) {
        return 'Resume';
      }
      return 'Play Now';
    }
    const t = resolveActiveTvTarget();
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

  const CHUNK_SIZE = 24;
  const episodeChunks = useMemo(() => {
    const eps = loadedSeason?.episodes || [];
    if (eps.length <= CHUNK_SIZE) return [eps];
    const chunks: TvEpisodeSummary[][] = [];
    for (let i = 0; i < eps.length; i += CHUNK_SIZE) {
      chunks.push(eps.slice(i, i + CHUNK_SIZE));
    }
    return chunks;
  }, [loadedSeason]);

  const visibleEpisodes = episodeChunks[episodeChunkIdx] || episodeChunks[0] || [];
  const castMembers = details?.cast || [];

  function renderCastStrip(spacedTopBorder = false) {
    if (!castMembers.length) return null;
    return (
      <section className={spacedTopBorder ? 'border-t border-white/10 pt-5 space-y-3' : 'space-y-3'}>
        <h2 className="text-base font-bold text-[#E0E0E6]">Cast</h2>
        <div className="flex gap-5 overflow-x-auto pb-1 hide-scrollbar">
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
              className="w-20 shrink-0 text-left group cursor-pointer"
            >
              <div className="h-24 w-20 overflow-hidden rounded-lg bg-[#131418] border border-[#1C1D24] group-hover:border-[#30323E] flex items-center justify-center">
                {member.profile_path ? (
                  <img src={member.profile_path} alt={member.name} loading="lazy" className="h-full w-full object-cover" />
                ) : (
                  <User className="h-5 w-5 text-[#6E717E]" />
                )}
              </div>
              <div className="mt-1.5 truncate text-[11px] font-semibold text-white">{member.name}</div>
              <div className="truncate text-[10px] text-[#9E9EA7]">{member.character}</div>
            </button>
          ))}
        </div>
      </section>
    );
  }

  return (
    <div className={isTv ? 'pb-14' : ''}>
      <div
        className={`relative flex flex-col justify-between overflow-hidden ${
          isTv
            ? 'min-h-[380px] sm:min-h-[440px] border-b border-[#1C1D24]'
            : 'min-h-[calc(100vh-4rem)] lg:min-h-screen'
        }`}
      >
        {movie.backdrop_path && (
          <img
            src={movie.backdrop_path}
            alt={movie.title}
            className="absolute inset-0 h-full w-full object-cover object-center"
          />
        )}
        <div className="absolute inset-0 bg-gradient-to-t from-[#07080B] via-[#07080B]/70 to-[#07080B]/20" />
        <div className="absolute inset-0 bg-gradient-to-r from-[#07080B]/95 via-[#07080B]/55 to-transparent" />

        <div className="relative z-10 px-4 sm:px-9 pt-6">
          <button
            type="button"
            onClick={() => navigate(-1)}
            className="inline-flex items-center gap-2 rounded-xl bg-[#131418]/90 border border-[#252730] px-4 py-2.5 text-sm font-semibold text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white cursor-pointer"
          >
            <ArrowLeft className="h-4 w-4" />
            <span>Back</span>
          </button>
        </div>

        <div className={`relative z-10 px-4 sm:px-9 pb-8 pt-10 flex flex-col ${isTv ? 'gap-6' : 'gap-7'}`}>
          <div className="flex flex-col sm:flex-row gap-7 items-start sm:items-end">
            {movie.poster_path && (
              <img
                src={movie.poster_path}
                alt={movie.title}
                className="w-36 sm:w-48 aspect-[2/3] rounded-2xl object-cover border border-[#30323E] shrink-0"
              />
            )}

            <div className="space-y-3.5 max-w-3xl">
              <h1 className="text-3xl sm:text-5xl font-extrabold tracking-tight text-white leading-[1.06]">
                {movie.title}
              </h1>

              <div className="flex flex-wrap items-center gap-3.5 text-sm sm:text-base text-[#E0E0E6] tabular-nums">
                {movie.rating_score > 0 && (
                  <span className="inline-flex items-center gap-1.5 font-bold text-white">
                    <Star className="h-4 w-4 text-[#E50914] fill-[#E50914]" />
                    <span>{movie.rating_score.toFixed(1)}</span>
                    {movie.vote_count > 0 && (
                      <span className="font-normal text-xs sm:text-sm text-[#9E9EA7]">
                        ({movie.vote_count.toLocaleString()} votes)
                      </span>
                    )}
                  </span>
                )}
                {movie.release_date && (
                  <span className="inline-flex items-center gap-1.5">
                    <Calendar className="h-4 w-4 text-[#9E9EA7]" />
                    {movie.release_date.slice(0, 4)}
                  </span>
                )}
                {movie.runtime > 0 && (
                  <span className="inline-flex items-center gap-1.5">
                    <Clock className="h-4 w-4 text-[#9E9EA7]" />
                    {formatRuntime(movie.runtime)}
                  </span>
                )}
                {movie.original_language && (
                  <span className="uppercase text-xs font-semibold text-[#9E9EA7]">{movie.original_language}</span>
                )}
                {isTv && details?.status && (
                  <span className="rounded-md bg-[#1C1D24] border border-[#30323E] px-2.5 py-0.5 text-xs font-semibold">
                    {details.is_ongoing ? 'Ongoing' : details.status}
                  </span>
                )}
              </div>

              {movie.genres.length > 0 && (
                <div className="flex flex-wrap gap-2">
                  {movie.genres.map((g) => (
                    <span
                      key={g.slug}
                      className="rounded-md bg-[#131418]/90 border border-[#252730] px-2.5 py-1 text-xs font-medium text-[#E0E0E6]"
                    >
                      {g.name}
                    </span>
                  ))}
                </div>
              )}

              {movie.overview && (
                <p className="text-sm sm:text-base leading-relaxed text-[#E0E0E6] max-w-[68ch]">{movie.overview}</p>
              )}

              <div className="flex flex-wrap items-center gap-3 pt-1">
                <button
                  type="button"
                  onClick={() => launchPlayer(isTv ? activeTarget : undefined)}
                  className="inline-flex items-center gap-2 rounded-xl bg-[#E50914] px-6 py-3 text-sm sm:text-base font-bold text-white hover:bg-[#FF3B30] cursor-pointer"
                >
                  <Play className="h-4 w-4 fill-current" />
                  <span>{primaryPlayLabel()}</span>
                </button>

                <button
                  type="button"
                  onClick={handleToggleWatchlist}
                  className="inline-flex items-center gap-2 rounded-xl bg-[#131418]/90 border border-[#252730] px-5 py-3 text-sm font-semibold text-white hover:bg-[#1C1D24] cursor-pointer"
                >
                  {isInWatchlist ? <Check className="h-4 w-4 text-[#E50914]" /> : <Plus className="h-4 w-4" />}
                  <span>{isInWatchlist ? 'In Watchlist' : 'Watchlist'}</span>
                </button>

                <button
                  type="button"
                  onClick={handleToggleMediaWatched}
                  className="inline-flex items-center gap-2 rounded-xl bg-[#131418]/90 border border-[#252730] px-5 py-3 text-sm font-semibold text-white hover:bg-[#1C1D24] cursor-pointer"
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
        <div className="px-4 sm:px-9 pt-8 space-y-10">
        {isTv && seasons.length > 0 && (
          <section className="space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="flex flex-wrap items-center gap-3">
                <h2 className="text-xl font-bold text-white">Episodes</h2>
                {seasons.length === 1 && (
                  <span className="text-xs font-semibold text-[#9E9EA7] tabular-nums">
                    {seasons[0].name || 'Season 1'} · {seasons[0].episode_count} eps
                  </span>
                )}
                {seasons.length > 4 && (
                  <div className="flex items-center gap-1.5">
                    <button
                      type="button"
                      disabled={currentSeasonIdx <= 0}
                      aria-label="Previous season"
                      onClick={() => loadSeason(seasons[currentSeasonIdx - 1].season_number, movie)}
                      className="flex h-9 w-9 items-center justify-center rounded-lg bg-[#131418] border border-[#252730] text-[#E0E0E6] hover:text-white disabled:opacity-35 cursor-pointer"
                    >
                      <ChevronLeft className="h-4 w-4" />
                    </button>
                    <select
                      aria-label="Select season"
                      value={selectedSeasonNum}
                      onChange={(e) => loadSeason(Number(e.target.value), movie)}
                      className="h-9 max-w-[260px] sm:max-w-xs rounded-lg bg-[#131418] border border-[#252730] px-3 text-sm font-semibold text-white"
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
                      className="flex h-9 w-9 items-center justify-center rounded-lg bg-[#131418] border border-[#252730] text-[#E0E0E6] hover:text-white disabled:opacity-35 cursor-pointer"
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
                  className="inline-flex items-center gap-1.5 rounded-lg bg-[#131418] border border-[#252730] px-3 py-1.5 text-xs font-semibold text-[#E0E0E6] hover:text-white cursor-pointer"
                >
                  <Check className={`h-3.5 w-3.5 ${allSeasonWatched ? 'text-[#E50914]' : ''}`} />
                  <span>{allSeasonWatched ? 'Unmark Season' : 'Mark Season Watched'}</span>
                </button>
              )}
            </div>

            {seasons.length >= 2 && seasons.length <= 4 && (
              <div className="flex flex-wrap gap-2">
                {seasons.map((s) => {
                  const active = s.season_number === selectedSeasonNum;
                  return (
                    <button
                      key={s.season_number}
                      type="button"
                      onClick={() => loadSeason(s.season_number, movie)}
                      className={`px-3.5 py-2 rounded-lg text-sm font-semibold transition-colors cursor-pointer ${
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
              <div className="flex flex-wrap items-center gap-1.5">
                {episodeChunks.map((chunk, idx) => {
                  const first = chunk[0]?.episode_number ?? idx * CHUNK_SIZE + 1;
                  const last = chunk[chunk.length - 1]?.episode_number ?? first;
                  const active = idx === episodeChunkIdx;
                  return (
                    <button
                      key={first}
                      type="button"
                      onClick={() => setEpisodeChunkIdx(idx)}
                      className={`px-3 py-1 rounded-md text-xs font-semibold tabular-nums cursor-pointer ${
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
                  <div key={i} className="h-24 rounded-xl bg-[#131418]" />
                ))}
              </div>
            ) : loadedSeason ? (
              <div className="grid grid-cols-1 xl:grid-cols-2 gap-3">
                {visibleEpisodes.map((ep) => {
                  const prog = episodeProgress[`${selectedSeasonNum}:${ep.episode_number}`];
                  const watched = Boolean(prog?.isCompleted);
                  const ratio = !watched && prog && prog.durationMs > 0 ? prog.positionMs / prog.durationMs : 0;

                  return (
                    <div
                      key={ep.episode_number}
                      className="flex items-center gap-3.5 rounded-xl bg-[#131418] border border-[#1C1D24] p-3 hover:border-[#30323E] transition-colors"
                    >
                      <button
                        type="button"
                        disabled={!ep.is_released}
                        onClick={() => launchPlayer({ season: selectedSeasonNum, episode: ep.episode_number })}
                        className="relative h-20 w-36 shrink-0 overflow-hidden rounded-lg bg-[#0E1015] disabled:opacity-45 cursor-pointer group"
                      >
                        {ep.still_path ? (
                          <img src={ep.still_path} alt={ep.name} loading="lazy" className="h-full w-full object-cover" />
                        ) : (
                          <div className="h-full w-full flex items-center justify-center text-xs text-[#6E717E]">
                            E{ep.episode_number}
                          </div>
                        )}
                        {ep.is_released && (
                          <div className="absolute inset-0 bg-black/35 flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
                            <Play className="h-6 w-6 text-white fill-white" />
                          </div>
                        )}
                        {ratio > 0 && (
                          <div className="absolute inset-x-0 bottom-0 h-1 bg-[#252730]">
                            <div className="h-full bg-[#E50914]" style={{ width: `${Math.round(ratio * 100)}%` }} />
                          </div>
                        )}
                      </button>

                      <button
                        type="button"
                        disabled={!ep.is_released}
                        onClick={() => launchPlayer({ season: selectedSeasonNum, episode: ep.episode_number })}
                        className="min-w-0 flex-1 text-left cursor-pointer disabled:cursor-default"
                      >
                        <div className="flex items-center gap-2">
                          <span className="text-xs font-bold text-[#9E9EA7] tabular-nums">E{ep.episode_number}</span>
                          <span className="truncate text-sm font-semibold text-white">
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
                        {ep.overview && <p className="mt-1 text-xs text-[#9E9EA7] line-clamp-2">{ep.overview}</p>}
                      </button>

                      {ep.is_released && (
                        <button
                          type="button"
                          onClick={() => handleToggleEpisodeWatched(ep)}
                          title={watched ? 'Mark unwatched' : 'Mark watched'}
                          aria-label={watched ? `Unmark episode ${ep.episode_number}` : `Mark episode ${ep.episode_number} watched`}
                          className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-lg border transition-colors cursor-pointer ${
                            watched
                              ? 'bg-[#E50914]/15 border-[#E50914] text-[#E50914]'
                              : 'bg-[#1C1D24] border-[#252730] text-[#9E9EA7] hover:text-white'
                          }`}
                        >
                          <Check className="h-4 w-4" />
                        </button>
                      )}
                    </div>
                  );
                })}
              </div>
            ) : null}
          </section>
        )}

        {renderCastStrip(false)}
        </div>
      )}
    </div>
  );
}
