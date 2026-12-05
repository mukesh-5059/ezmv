import '@videojs/react/video/skin.css';
import { HlsJsVideo } from '@videojs/react/media/hlsjs-video';
import { Video, VideoPlayer, VideoSkin } from '@videojs/react/video';
import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import {
  ArrowLeft,
  Captions,
  Check,
  Copy,
  ExternalLink,
  Layers,
  Loader2,
  RefreshCw,
  SkipForward,
  X,
} from 'lucide-react';
import type {
  EvaluatedStream,
  MediaType,
  MovieSummary,
  RankedStreamsResult,
  SubtitleTrack,
  TvSeasonSummary,
} from '../types/api';
import { apiClient } from '../lib/apiClient';
import { getCachedMovieSummary } from '../lib/movieCache';
import { loadSettings, saveSettings } from '../lib/settings';
import { storage, toMovieSummary } from '../lib/storage';
import { buildExternalPlayerUrls, formatBytes, rankStreamsForBrowser } from '../lib/streamRanker';
import { fetchSubtitleAsVttUrl } from '../lib/subtitles';

interface PlayerLocationState {
  movie?: MovieSummary;
  season?: number;
  episode?: number;
  initialPositionSec?: number;
  openManualPicker?: boolean;
  seasons?: TvSeasonSummary[];
  seriesStatus?: string | null;
  isOngoing?: boolean;
}

const FONT_SIZE_MAP = {
  small: '0.92rem',
  medium: '1.15rem',
  large: '1.45rem',
};

export function PlayerPage() {
  const { mediaType = 'movie', id = '' } = useParams<{ mediaType: MediaType; id: string }>();
  const location = useLocation();
  const navigate = useNavigate();
  const navState = (location.state as PlayerLocationState | null) || {};

  const [movie, setMovie] = useState<MovieSummary | null>(
    () => navState.movie || getCachedMovieSummary(mediaType as MediaType, id),
  );
  const season = navState.season;
  const episode = navState.episode;

  const [statusMessage, setStatusMessage] = useState('Finding playable streams…');
  const [loadingStreams, setLoadingStreams] = useState(true);
  const [ranked, setRanked] = useState<RankedStreamsResult | null>(null);
  const [activeStream, setActiveStream] = useState<EvaluatedStream | null>(null);
  const [streamError, setStreamError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [copiedUrl, setCopiedUrl] = useState<string | null>(null);

  const [panel, setPanel] = useState<'none' | 'sources' | 'subtitles'>(
    navState.openManualPicker ? 'sources' : 'none',
  );

  const [subtitles, setSubtitles] = useState<SubtitleTrack[]>([]);
  const [selectedSub, setSelectedSub] = useState<SubtitleTrack | null>(null);
  const [subLangFilter, setSubLangFilter] = useState<string>(() => loadSettings().preferredSubtitleLang);
  const [subVttUrl, setSubVttUrl] = useState<string | null>(null);
  const [subRawText, setSubRawText] = useState<string>('');
  const [subDelay, setSubDelay] = useState<number>(() => loadSettings().subtitleDelaySeconds);
  const [subSize, setSubSize] = useState<'small' | 'medium' | 'large'>(() => loadSettings().subtitleFontSize);

  const [showUpNext, setShowUpNext] = useState(false);

  const videoRef = useRef<HTMLVideoElement | null>(null);
  const resumeSecRef = useRef<number>(navState.initialPositionSec || 0);
  const didInitialSeekRef = useRef(false);
  const lastSaveTimeRef = useRef(0);
  const triedUrlsRef = useRef<Set<string>>(new Set());

  useEffect(() => {
    if (movie) return;
    storage.getLibraryItem(id.startsWith('tt') ? id : '', Number(id) || null, mediaType as MediaType).then((lib) => {
      if (lib) setMovie(toMovieSummary(lib));
    });
  }, [movie, id, mediaType]);

  const effectiveImdb = movie?.imdb_id || (id.startsWith('tt') ? id : '');

  const resolveAndRank = useCallback(
    async (refresh = false) => {
      if (!effectiveImdb) {
        setLoadingStreams(false);
        setStreamError('Missing IMDb identifier for stream lookup.');
        return;
      }
      setLoadingStreams(true);
      setStreamError(null);
      setNotice(null);
      triedUrlsRef.current.clear();
      setStatusMessage('Searching providers for best stream…');

      const controller = new AbortController();
      try {
        const res = await apiClient.fetchStreamsSSE(
          {
            imdbId: effectiveImdb,
            mediaType: mediaType as MediaType,
            season,
            episode,
            originalLanguage: movie?.original_language,
            refresh,
          },
          {
            signal: controller.signal,
            onProgress: (p) => {
              if (p.status === 'searching') setStatusMessage(`Checking ${p.provider}…`);
              else if (p.status === 'resolved' && p.count) {
                setStatusMessage(`${p.provider} found ${p.count} streams…`);
              }
            },
          },
        );

        if (!res.streams.length) {
          setRanked({ topStream: null, playableStreams: [], fallbackStreams: [], externalOnlyStreams: [], failedStreams: [] });
          setActiveStream(null);
          setStreamError('No streams returned for this title.');
          setLoadingStreams(false);
          return;
        }

        const result = await rankStreamsForBrowser(res.streams, {
          runtimeMinutes: movie?.runtime,
          onProgress: setStatusMessage,
        });
        setRanked(result);

        if (result.topStream && !navState.openManualPicker) {
          triedUrlsRef.current.add(result.topStream.url);
          setActiveStream(result.topStream);
        } else if (result.topStream) {
          triedUrlsRef.current.add(result.topStream.url);
          setActiveStream(result.topStream);
        } else {
          setActiveStream(null);
          setStreamError('Only external-player streams are available for this title.');
        }
      } catch (err) {
        if (err instanceof DOMException && err.name === 'AbortError') return;
        setStreamError(err instanceof Error ? err.message : 'Unable to load streams');
      } finally {
        setLoadingStreams(false);
      }
    },
    [effectiveImdb, mediaType, season, episode, movie?.original_language, movie?.runtime, navState.openManualPicker],
  );

  useEffect(() => {
    resolveAndRank(false);
  }, [resolveAndRank]);

  useEffect(() => {
    if (!effectiveImdb) return;
    apiClient
      .getSubtitles(mediaType as MediaType, effectiveImdb, { season, episode })
      .then((tracks) => {
        setSubtitles(tracks);
        const pref = loadSettings().preferredSubtitleLang.toLowerCase();
        const match = tracks.find((t) => t.language.toLowerCase() === pref) || null;
        if (match) setSelectedSub(match);
      })
      .catch(() => {});
  }, [effectiveImdb, mediaType, season, episode]);

  useEffect(() => {
    let active = true;
    let createdUrl: string | null = null;

    if (!selectedSub) {
      setSubVttUrl(null);
      setSubRawText('');
      return;
    }

    fetchSubtitleAsVttUrl(selectedSub.url, subDelay)
      .then(({ blobUrl, rawText }) => {
        if (!active) {
          URL.revokeObjectURL(blobUrl);
          return;
        }
        createdUrl = blobUrl;
        setSubVttUrl(blobUrl);
        setSubRawText(rawText);
      })
      .catch(() => {
        if (active) setSubVttUrl(null);
      });

    return () => {
      active = false;
      if (createdUrl) URL.revokeObjectURL(createdUrl);
    };
  }, [selectedSub]);

  useEffect(() => {
    if (!selectedSub || !subRawText) return;
    let active = true;
    let createdUrl: string | null = null;
    fetchSubtitleAsVttUrl(selectedSub.url, subDelay, subRawText).then(({ blobUrl }) => {
      if (!active) {
        URL.revokeObjectURL(blobUrl);
        return;
      }
      createdUrl = blobUrl;
      setSubVttUrl(blobUrl);
    });
    return () => {
      active = false;
      if (createdUrl) URL.revokeObjectURL(createdUrl);
    };
  }, [subDelay, selectedSub, subRawText]);

  const persistProgress = useCallback(
    async (completed = false) => {
      const el = videoRef.current;
      if (!movie || !el || !el.duration || Number.isNaN(el.duration)) return;
      const posMs = Math.round(el.currentTime * 1000);
      const durMs = Math.round(el.duration * 1000);
      if (posMs < 5000 && !completed) return;

      const entry = {
        imdbId: movie.imdb_id,
        tmdbId: movie.tmdb_id,
        title: movie.title,
        posterPath: movie.poster_path,
        backdropPath: movie.backdrop_path,
        mediaType: movie.media_type,
        season,
        episode,
        positionMs: posMs,
        durationMs: durMs,
        updatedAt: Date.now(),
        overview: movie.overview,
        releaseDate: movie.release_date,
        ratingScore: movie.rating_score,
        voteCount: movie.vote_count,
        genres: movie.genres.map((g) => g.name),
        originalLanguage: movie.original_language,
        seasons: navState.seasons,
        seriesStatus: navState.seriesStatus,
        isOngoing: navState.isOngoing,
      };

      if (completed || posMs / durMs >= 0.92) await storage.markCompleted(entry);
      else await storage.saveContinueWatching(entry);
    },
    [movie, season, episode, navState.seasons, navState.seriesStatus, navState.isOngoing],
  );

  useEffect(() => {
    return () => {
      persistProgress(false);
    };
  }, [persistProgress]);

  function handleLoadedMetadata() {
    const el = videoRef.current;
    if (!el) return;
    if (!didInitialSeekRef.current && resumeSecRef.current > 5 && el.duration > resumeSecRef.current) {
      el.currentTime = resumeSecRef.current;
      didInitialSeekRef.current = true;
    }
  }

  function handleTimeUpdate() {
    const el = videoRef.current;
    if (!el || !el.duration) return;
    resumeSecRef.current = el.currentTime;
    const ratio = el.currentTime / el.duration;
    if (mediaType === 'tv' && ratio >= 0.9 && !showUpNext) setShowUpNext(true);

    const now = Date.now();
    if (now - lastSaveTimeRef.current >= 5000) {
      lastSaveTimeRef.current = now;
      persistProgress(false);
    }
  }

  function handlePlaybackError() {
    if (!ranked || !activeStream) return;
    const nextCandidate = ranked.playableStreams.find((s) => !triedUrlsRef.current.has(s.url));
    if (nextCandidate) {
      triedUrlsRef.current.add(nextCandidate.url);
      didInitialSeekRef.current = false;
      setNotice(`Switching to backup stream (${nextCandidate.quality} · ${nextCandidate.provider})…`);
      setActiveStream(nextCandidate);
      return;
    }
    setActiveStream(null);
    setStreamError('Browser could not play the available stream formats directly. Try an external player like VLC.');
  }

  function selectManualStream(stream: EvaluatedStream) {
    if (!stream.browserCompatible) {
      copyToClipboard(stream.url);
      return;
    }
    if (videoRef.current?.currentTime) resumeSecRef.current = videoRef.current.currentTime;
    didInitialSeekRef.current = false;
    triedUrlsRef.current.add(stream.url);
    setStreamError(null);
    setNotice(null);
    setActiveStream(stream);
    setPanel('none');
  }

  async function copyToClipboard(url: string) {
    try {
      await navigator.clipboard.writeText(url);
      setCopiedUrl(url);
      setTimeout(() => setCopiedUrl(null), 2500);
    } catch {
      // Ignore clipboard permission denials
    }
  }

  function goToNextEpisode() {
    if (mediaType !== 'tv' || !season || !episode || !movie) return;
    persistProgress(true);
    didInitialSeekRef.current = false;
    resumeSecRef.current = 0;
    setShowUpNext(false);
    navigate(`/play/tv/${movie.imdb_id || movie.tmdb_id}`, {
      replace: true,
      state: {
        ...navState,
        movie,
        season,
        episode: episode + 1,
        initialPositionSec: 0,
      },
    });
  }

  const availableLanguages = useMemo(() => {
    const langs = new Set<string>(['All']);
    for (const s of subtitles) if (s.language) langs.add(s.language);
    return Array.from(langs);
  }, [subtitles]);

  const visibleSubtitles = useMemo(() => {
    if (!subLangFilter || subLangFilter === 'All') return subtitles;
    return subtitles.filter((s) => s.language.toLowerCase() === subLangFilter.toLowerCase());
  }, [subtitles, subLangFilter]);

  const headingTitle = movie?.title
    ? mediaType === 'tv' && season && episode
      ? `${movie.title} · S${season} E${episode}`
      : movie.title
    : 'Playback';

  const externalFallbackList = [
    ...(ranked?.externalOnlyStreams || []),
    ...(ranked?.playableStreams.filter((s) => s.kind === 'mkv') || []),
  ];

  return (
    <div
      className="fixed inset-0 z-50 bg-[#07080B] text-white flex flex-col"
      style={{ '--ezmv-sub-size': FONT_SIZE_MAP[subSize] } as CSSProperties}
    >
      <header className="h-14 px-4 sm:px-6 bg-[#0E1015]/95 border-b border-[#1C1D24] flex items-center justify-between gap-4 shrink-0">
        <div className="flex items-center gap-3 min-w-0">
          <button
            type="button"
            onClick={() => navigate(-1)}
            aria-label="Exit player"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#252730] text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white cursor-pointer"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <div className="min-w-0">
            <h1 className="truncate text-sm sm:text-base font-bold text-white">{headingTitle}</h1>
            {activeStream && (
              <div className="truncate text-[11px] text-[#9E9EA7] tabular-nums">
                {activeStream.quality} · {activeStream.provider}
                {activeStream.metrics?.headroomRatio ? ` · ${activeStream.metrics.headroomRatio.toFixed(1)}x speed` : ''}
              </div>
            )}
          </div>
        </div>

        <div className="flex items-center gap-2 shrink-0">
          <button
            type="button"
            onClick={() => setPanel((p) => (p === 'subtitles' ? 'none' : 'subtitles'))}
            className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-1.5 text-xs font-semibold cursor-pointer ${
              panel === 'subtitles'
                ? 'bg-[#E50914] border-[#E50914] text-white'
                : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
            }`}
          >
            <Captions className="h-4 w-4" />
            <span className="hidden sm:inline">Subtitles</span>
          </button>

          <button
            type="button"
            onClick={() => setPanel((p) => (p === 'sources' ? 'none' : 'sources'))}
            className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-1.5 text-xs font-semibold cursor-pointer ${
              panel === 'sources'
                ? 'bg-[#E50914] border-[#E50914] text-white'
                : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
            }`}
          >
            <Layers className="h-4 w-4" />
            <span className="hidden sm:inline">Switch Stream</span>
          </button>
        </div>
      </header>

      <div className="relative flex-1 min-h-0 flex items-center justify-center bg-black">
        {loadingStreams ? (
          <div className="flex flex-col items-center gap-3 text-center px-6">
            <Loader2 className="h-8 w-8 animate-spin text-[#E50914]" />
            <div className="text-sm font-semibold text-white">{statusMessage}</div>
          </div>
        ) : activeStream ? (
          <div className="relative w-full h-full flex items-center justify-center">
            <VideoPlayer poster={movie?.backdrop_path || movie?.poster_path || ''}>
              <VideoSkin className="w-full h-full max-h-full">
                {activeStream.kind === 'hls' ? (
                  <HlsJsVideo
                    key={activeStream.url}
                    ref={videoRef}
                    src={activeStream.url}
                    autoPlay
                    playsInline
                    preload="auto"
                    onLoadedMetadata={handleLoadedMetadata}
                    onTimeUpdate={handleTimeUpdate}
                    onEnded={() => persistProgress(true)}
                    onError={handlePlaybackError}
                  >
                    {subVttUrl && selectedSub && (
                      <track
                        key={subVttUrl}
                        kind="subtitles"
                        src={subVttUrl}
                        srcLang="en"
                        label={selectedSub.name || selectedSub.language}
                        default
                      />
                    )}
                  </HlsJsVideo>
                ) : (
                  <Video
                    key={activeStream.url}
                    ref={videoRef}
                    src={activeStream.url}
                    autoPlay
                    playsInline
                    preload="auto"
                    onLoadedMetadata={handleLoadedMetadata}
                    onTimeUpdate={handleTimeUpdate}
                    onEnded={() => persistProgress(true)}
                    onError={handlePlaybackError}
                  >
                    {subVttUrl && selectedSub && (
                      <track
                        key={subVttUrl}
                        kind="subtitles"
                        src={subVttUrl}
                        srcLang="en"
                        label={selectedSub.name || selectedSub.language}
                        default
                      />
                    )}
                  </Video>
                )}
              </VideoSkin>
            </VideoPlayer>

            {notice && (
              <div className="pointer-events-none absolute top-4 left-1/2 -translate-x-1/2 rounded-full bg-[#131418]/90 border border-[#30323E] px-4 py-1.5 text-xs font-medium text-[#E0E0E6]">
                {notice}
              </div>
            )}

            {showUpNext && mediaType === 'tv' && season && episode && (
              <div className="absolute bottom-20 right-6 z-20 rounded-xl bg-[#131418]/95 border border-[#30323E] p-3.5 flex items-center gap-3">
                <div className="text-xs">
                  <div className="font-bold text-white">Up Next</div>
                  <div className="text-[#9E9EA7]">
                    Season {season} · Episode {episode + 1}
                  </div>
                </div>
                <button
                  type="button"
                  onClick={goToNextEpisode}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-[#E50914] px-3.5 py-2 text-xs font-bold text-white hover:bg-[#FF3B30] cursor-pointer"
                >
                  <SkipForward className="h-3.5 w-3.5" />
                  <span>Play Next</span>
                </button>
              </div>
            )}
          </div>
        ) : (
          <div className="max-w-md w-full mx-4 rounded-2xl bg-[#131418] border border-[#252730] p-6 space-y-4 text-center">
            <h2 className="text-lg font-bold text-white">External Player Needed</h2>
            <p className="text-sm text-[#9E9EA7]">
              {streamError || 'This title uses video formats or host headers that web browsers block directly.'}
            </p>
            <div className="flex flex-col gap-2.5 text-left">
              {externalFallbackList.slice(0, 3).map((s) => {
                const { androidIntentUrl, isAndroid, vlcUrl } = buildExternalPlayerUrls(s.url);
                return (
                  <div
                    key={s.url}
                    className="rounded-xl bg-[#1C1D24] border border-[#252730] p-3 flex items-center justify-between gap-3"
                  >
                    <div className="min-w-0">
                      <div className="truncate text-xs font-bold text-white">
                        {s.quality} · {s.provider}
                      </div>
                      <div className="truncate text-[11px] text-[#9E9EA7]">
                        {s.incompatibilityReason || s.kind.toUpperCase()}
                      </div>
                    </div>
                    <div className="flex items-center gap-1.5 shrink-0">
                      <a
                        href={isAndroid ? androidIntentUrl : vlcUrl}
                        className="inline-flex items-center gap-1 rounded-lg bg-[#E50914] px-2.5 py-1.5 text-xs font-semibold text-white"
                      >
                        <ExternalLink className="h-3 w-3" />
                        <span>Open VLC</span>
                      </a>
                      <button
                        type="button"
                        onClick={() => copyToClipboard(s.url)}
                        className="inline-flex items-center gap-1 rounded-lg bg-[#252730] px-2.5 py-1.5 text-xs font-semibold text-white cursor-pointer"
                      >
                        {copiedUrl === s.url ? <Check className="h-3 w-3 text-emerald-400" /> : <Copy className="h-3 w-3" />}
                        <span>{copiedUrl === s.url ? 'Copied' : 'Copy'}</span>
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
            <button
              type="button"
              onClick={() => resolveAndRank(true)}
              className="inline-flex items-center gap-2 rounded-xl bg-[#1C1D24] border border-[#30323E] px-4 py-2 text-xs font-semibold text-white hover:bg-[#252730] cursor-pointer"
            >
              <RefreshCw className="h-3.5 w-3.5" />
              <span>Retry Search</span>
            </button>
          </div>
        )}

        {panel !== 'none' && (
          <aside className="absolute top-0 right-0 bottom-0 z-30 w-full sm:w-96 bg-[#0E1015] border-l border-[#1C1D24] flex flex-col">
            <div className="h-12 px-4 border-b border-[#1C1D24] flex items-center justify-between">
              <h2 className="text-sm font-bold text-white">
                {panel === 'sources' ? 'Switch Stream' : 'Subtitles & Timing'}
              </h2>
              <button
                type="button"
                aria-label="Close panel"
                onClick={() => setPanel('none')}
                className="p-1.5 rounded-lg text-[#9E9EA7] hover:text-white cursor-pointer"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            {panel === 'sources' ? (
              <div className="flex-1 overflow-y-auto p-4 space-y-5 scrollbar-thin">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-semibold text-[#9E9EA7]">
                    Playable in Browser ({ranked?.playableStreams.length ?? 0})
                  </span>
                  <button
                    type="button"
                    onClick={() => resolveAndRank(true)}
                    className="inline-flex items-center gap-1 text-xs font-semibold text-[#E50914] cursor-pointer"
                  >
                    <RefreshCw className="h-3 w-3" />
                    <span>Refresh</span>
                  </button>
                </div>

                <div className="space-y-2">
                  {(ranked?.playableStreams || []).map((s) => {
                    const isCurrent = activeStream?.url === s.url;
                    const sizeLabel = s.formatted_size || formatBytes(s.size_bytes);
                    return (
                      <div
                        key={s.url}
                        className={`rounded-xl border p-3 transition-colors ${
                          isCurrent
                            ? 'bg-[#E50914]/15 border-[#E50914]'
                            : 'bg-[#131418] border-[#1C1D24] hover:border-[#30323E]'
                        }`}
                      >
                        <button
                          type="button"
                          onClick={() => selectManualStream(s)}
                          className="w-full text-left cursor-pointer"
                        >
                          <div className="flex items-center justify-between gap-2">
                            <span className="text-sm font-bold text-white">
                              {s.quality} · {s.provider}
                            </span>
                            <span className="rounded bg-[#1C1D24] px-1.5 py-0.5 text-[10px] font-semibold uppercase text-[#E0E0E6]">
                              {s.kind}
                            </span>
                          </div>
                          <div className="mt-1 flex flex-wrap items-center gap-2 text-xs text-[#9E9EA7] tabular-nums">
                            {sizeLabel && <span>{sizeLabel}</span>}
                            {s.metrics?.headroomRatio ? <span>{s.metrics.headroomRatio.toFixed(1)}x speed</span> : null}
                            {s.languages?.length ? <span>{s.languages.join(', ')}</span> : null}
                          </div>
                        </button>
                        <div className="mt-2 pt-2 border-t border-[#1C1D24] flex items-center gap-3 text-[11px]">
                          <a
                            href={buildExternalPlayerUrls(s.url).vlcUrl}
                            className="inline-flex items-center gap-1 text-[#9E9EA7] hover:text-white"
                          >
                            <ExternalLink className="h-3 w-3" />
                            <span>VLC</span>
                          </a>
                          <button
                            type="button"
                            onClick={() => copyToClipboard(s.url)}
                            className="inline-flex items-center gap-1 text-[#9E9EA7] hover:text-white cursor-pointer"
                          >
                            <Copy className="h-3 w-3" />
                            <span>{copiedUrl === s.url ? 'Copied' : 'Copy Link'}</span>
                          </button>
                        </div>
                      </div>
                    );
                  })}
                </div>

                {(ranked?.externalOnlyStreams.length ?? 0) > 0 && (
                  <div className="space-y-2 pt-2">
                    <div className="text-xs font-semibold text-[#9E9EA7]">
                      External Player Only ({ranked?.externalOnlyStreams.length})
                    </div>
                    {ranked?.externalOnlyStreams.map((s) => {
                      const { vlcUrl, androidIntentUrl, isAndroid } = buildExternalPlayerUrls(s.url);
                      return (
                        <div
                          key={s.url}
                          className="rounded-xl bg-[#131418] border border-[#1C1D24] p-3 flex items-center justify-between gap-2"
                        >
                          <div className="min-w-0">
                            <div className="truncate text-xs font-bold text-white">
                              {s.quality} · {s.provider}
                            </div>
                            <div className="truncate text-[11px] text-[#6E717E]">{s.incompatibilityReason}</div>
                          </div>
                          <div className="flex items-center gap-1.5 shrink-0">
                            <a
                              href={isAndroid ? androidIntentUrl : vlcUrl}
                              className="rounded-lg bg-[#1C1D24] border border-[#30323E] px-2.5 py-1 text-xs font-semibold text-white"
                            >
                              VLC
                            </a>
                            <button
                              type="button"
                              onClick={() => copyToClipboard(s.url)}
                              className="rounded-lg bg-[#1C1D24] border border-[#30323E] px-2.5 py-1 text-xs font-semibold text-white cursor-pointer"
                            >
                              {copiedUrl === s.url ? 'Copied' : 'Copy'}
                            </button>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>
            ) : (
              <div className="flex-1 overflow-y-auto p-4 space-y-4 scrollbar-thin">
                <div className="rounded-xl bg-[#131418] border border-[#1C1D24] p-3 space-y-3">
                  <div className="flex items-center justify-between text-xs">
                    <span className="text-[#9E9EA7]">Timing Offset</span>
                    <div className="flex items-center gap-1.5 tabular-nums">
                      <button
                        type="button"
                        onClick={() => {
                          const next = Number((subDelay - 0.5).toFixed(1));
                          setSubDelay(next);
                          saveSettings({ subtitleDelaySeconds: next });
                        }}
                        className="px-2 py-1 rounded bg-[#1C1D24] text-white cursor-pointer"
                      >
                        -0.5s
                      </button>
                      <span className="w-12 text-center font-semibold text-white">{subDelay}s</span>
                      <button
                        type="button"
                        onClick={() => {
                          const next = Number((subDelay + 0.5).toFixed(1));
                          setSubDelay(next);
                          saveSettings({ subtitleDelaySeconds: next });
                        }}
                        className="px-2 py-1 rounded bg-[#1C1D24] text-white cursor-pointer"
                      >
                        +0.5s
                      </button>
                    </div>
                  </div>

                  <div className="flex items-center justify-between text-xs">
                    <span className="text-[#9E9EA7]">Size</span>
                    <div className="flex gap-1">
                      {(['small', 'medium', 'large'] as const).map((sz) => (
                        <button
                          key={sz}
                          type="button"
                          onClick={() => {
                            setSubSize(sz);
                            saveSettings({ subtitleFontSize: sz });
                          }}
                          className={`px-2.5 py-1 rounded capitalize cursor-pointer ${
                            subSize === sz ? 'bg-[#E50914] text-white font-semibold' : 'bg-[#1C1D24] text-[#9E9EA7]'
                          }`}
                        >
                          {sz}
                        </button>
                      ))}
                    </div>
                  </div>
                </div>

                <div className="flex flex-wrap gap-1.5">
                  {availableLanguages.map((lang) => (
                    <button
                      key={lang}
                      type="button"
                      onClick={() => setSubLangFilter(lang)}
                      className={`px-2.5 py-1 rounded-full text-xs font-semibold cursor-pointer ${
                        subLangFilter.toLowerCase() === lang.toLowerCase()
                          ? 'bg-[#E50914] text-white'
                          : 'bg-[#131418] border border-[#252730] text-[#9E9EA7]'
                      }`}
                    >
                      {lang}
                    </button>
                  ))}
                </div>

                <button
                  type="button"
                  onClick={() => setSelectedSub(null)}
                  className={`w-full text-left rounded-xl border px-3 py-2.5 text-xs font-semibold cursor-pointer ${
                    !selectedSub
                      ? 'bg-[#E50914]/15 border-[#E50914] text-white'
                      : 'bg-[#131418] border-[#1C1D24] text-[#9E9EA7]'
                  }`}
                >
                  Off (No Subtitles)
                </button>

                <div className="space-y-1.5">
                  {visibleSubtitles.map((track) => {
                    const active = selectedSub?.url === track.url;
                    return (
                      <button
                        key={track.url}
                        type="button"
                        onClick={() => setSelectedSub(track)}
                        className={`w-full text-left rounded-xl border p-3 cursor-pointer ${
                          active
                            ? 'bg-[#E50914]/15 border-[#E50914] text-white'
                            : 'bg-[#131418] border-[#1C1D24] text-[#E0E0E6] hover:border-[#30323E]'
                        }`}
                      >
                        <div className="truncate text-xs font-semibold">{track.name}</div>
                        <div className="text-[11px] text-[#9E9EA7] mt-0.5">{track.language}</div>
                      </button>
                    );
                  })}
                </div>
              </div>
            )}
          </aside>
        )}
      </div>
    </div>
  );
}
