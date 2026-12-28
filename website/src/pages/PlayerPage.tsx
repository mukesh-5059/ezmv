import '@videojs/react/video/skin.css';
import Hls from 'hls.js';
import { HlsJsVideo, type HlsJsAdapter } from '@videojs/react/media/hlsjs-video';
import { Video, VideoPlayer, VideoSkin } from '@videojs/react/video';
import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import {
  ArrowLeft,
  Captions,
  Check,
  ChevronDown,
  ChevronRight,
  Copy,
  Layers,
  ListVideo,
  Loader2,
  Play,
  RefreshCw,
  Shield,
  ShieldOff,
  SkipForward,
} from 'lucide-react';
import type {
  EmbedProvider,
  EpisodeProgressRecord,
  EvaluatedStream,
  ExternalPlayerId,
  MediaType,
  MovieSummary,
  RankedStreamsResult,
  SubtitleTrack,
  TvEpisodeSummary,
  TvSeasonResponse,
  TvSeasonSummary,
} from '../types';
import { apiClient } from '../lib/apiClient';
import { getCachedMovieSummary } from '../lib/movieCache';
import { loadSettings, saveSettings } from '../lib/settings';
import { storage, toMovieSummary } from '../lib/storage';
import { buildEmbedBatches, rankStreamsForBrowser } from '../lib/streamRanker';
import { fetchSubtitleAsVttUrl, normalizeSubtitleLanguage } from '../lib/subtitles';
import {
  EmbedAdBlockTip,
  ExternalPlayerSelect,
  ExternalPlayerTrigger,
  PlayerDrawers,
  type EmbeddedSubtitleOption,
  type PlayerPanel,
  type SubtitleLanguageOption,
} from '../components/PlayerDrawers';

interface PlayerLocationState {
  movie?: MovieSummary;
  season?: number;
  episode?: number;
  absoluteEpisode?: number;
  tvdbSeason?: number;
  tvdbEpisode?: number;
  initialPositionSec?: number;
  openManualPicker?: boolean;
  preferEmbedProviderId?: string;
  seasons?: TvSeasonSummary[];
  seriesStatus?: string | null;
  isOngoing?: boolean;
}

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
  const [embedProviders, setEmbedProviders] = useState<EmbedProvider[] | undefined>(undefined);

  const [panel, setPanel] = useState<PlayerPanel>(navState.openManualPicker ? 'sources' : 'none');
  const [renderedPanel, setRenderedPanel] = useState<Exclude<PlayerPanel, 'none'>>(
    navState.openManualPicker ? 'sources' : 'sources',
  );

  const [seasons, setSeasons] = useState<TvSeasonSummary[]>(navState.seasons || []);
  const [drawerSeasonNum, setDrawerSeasonNum] = useState<number>(season || 1);
  const [seasonCache, setSeasonCache] = useState<Record<number, TvSeasonResponse>>({});
  const [loadingDrawerSeason, setLoadingDrawerSeason] = useState(false);
  const [drawerEpProgress, setDrawerEpProgress] = useState<Record<string, EpisodeProgressRecord>>({});

  const [subtitles, setSubtitles] = useState<SubtitleTrack[]>([]);
  const [loadingSubtitles, setLoadingSubtitles] = useState(false);
  const [embeddedSubTracks, setEmbeddedSubTracks] = useState<EmbeddedSubtitleOption[]>([]);
  const [selectedSub, setSelectedSub] = useState<SubtitleTrack | null>(null);
  const [externalSubActive, setExternalSubActive] = useState(false);
  const [subLangFilter, setSubLangFilter] = useState<string>(() => loadSettings().preferredSubtitleLang || 'All');
  const [subSearchQuery, setSubSearchQuery] = useState('');
  const [subVttUrl, setSubVttUrl] = useState<string | null>(null);
  const [subDelay, setSubDelay] = useState<number>(() => loadSettings().subtitleDelaySeconds);
  const [subSize, setSubSize] = useState<number>(() => loadSettings().subtitleFontSize);
  const [externalPlayer, setExternalPlayer] = useState<ExternalPlayerId>(() => loadSettings().preferredExternalPlayer);
  const [allowEmbedPopups, setAllowEmbedPopups] = useState(() => loadSettings().blockEmbedPopups === false);
  const [titleLastEmbedId, setTitleLastEmbedId] = useState<string | null>(null);
  const [titleLastEmbedLoaded, setTitleLastEmbedLoaded] = useState(false);
  const [failedEmbedIds, setFailedEmbedIds] = useState<string[]>([]);
  const [openFallbackBatches, setOpenFallbackBatches] = useState<Record<string, boolean>>({});
  const [tvdbRouting, setTvdbRouting] = useState<{ season?: number; episode?: number; anilistId?: number; malId?: number; animeEpisode?: number }>({});

  const [showUpNext, setShowUpNext] = useState(false);

  const videoRef = useRef<HTMLVideoElement | null>(null);
  const hlsAdapterRef = useRef<HlsJsAdapter | null>(null);
  const extTrackRef = useRef<HTMLTrackElement | null>(null);
  const chromeHeaderRef = useRef<HTMLDivElement | null>(null);
  const chromeTimerRef = useRef<number | null>(null);
  const streamAbortRef = useRef<AbortController | null>(null);
  const activeStreamRef = useRef<EvaluatedStream | null>(null);
  const subRawTextRef = useRef<{ url: string; rawText: string } | null>(null);
  const shouldEnableExternalRef = useRef(false);
  const resumeSecRef = useRef<number>(navState.initialPositionSec || 0);
  const durationSecRef = useRef<number>(0);
  const didInitialSeekRef = useRef(false);
  const lastSaveTimeRef = useRef(0);
  const triedUrlsRef = useRef<Set<string>>(new Set());
  const embedAttemptRef = useRef<{ id: string; at: number } | null>(null);
  const didAutoSelectEmbedRef = useRef<string | null>(null);
  const ensuredMediaRef = useRef<{ sessionKey: string; mediaKey: string } | null>(null);
  const seriesMetaRef = useRef({
    seasons: navState.seasons,
    seriesStatus: navState.seriesStatus,
    isOngoing: navState.isOngoing,
  });
  const playbackSessionKey = `${mediaType}:${movie?.imdb_id || movie?.tmdb_id || id}:${season ?? 0}:${episode ?? 0}`;
  const routeSessionKey = `${mediaType}:${id}:${season ?? 0}:${episode ?? 0}`;

  activeStreamRef.current = activeStream;

  useEffect(() => {
    if (!notice) return;
    const t = window.setTimeout(() => setNotice(null), 4500);
    return () => window.clearTimeout(t);
  }, [notice]);

  function togglePanel(target: Exclude<PlayerPanel, 'none'>) {
    const next = panel === target ? 'none' : target;
    if (next !== 'none') setRenderedPanel(next);
    setPanel(next);
  }

  function handleExternalPlayerChange(next: ExternalPlayerId) {
    setExternalPlayer(next);
    saveSettings({ preferredExternalPlayer: next });
  }

  useEffect(() => {
    function onKeyDown(e: KeyboardEvent) {
      if (e.key === 'Escape' && panel !== 'none') setPanel('none');
    }
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [panel]);

  useEffect(() => {
    resumeSecRef.current = navState.initialPositionSec || 0;
    durationSecRef.current = 0;
    didInitialSeekRef.current = false;
    setShowUpNext(false);
    if (season) setDrawerSeasonNum(season);
  }, [season, episode, navState.initialPositionSec]);

  useEffect(() => {
    let active = true;
    setTitleLastEmbedLoaded(false);
    const imdbKey = movie?.imdb_id || (id.startsWith('tt') ? id : '');
    const tmdbKey = movie?.tmdb_id || (id.startsWith('tt') ? null : Number(id) || null);
    storage.getLibraryItem(imdbKey, tmdbKey, mediaType as MediaType).then(async (lib) => {
      if (!active) return;
      if (!movie && lib) setMovie(toMovieSummary(lib));
      setTitleLastEmbedId(lib?.lastEmbedProviderId ?? null);
      setTitleLastEmbedLoaded(true);
      if (navState.initialPositionSec !== undefined || didInitialSeekRef.current || resumeSecRef.current > 5) return;
      if (mediaType === 'tv' && season && episode) {
        const epRec = await storage.getEpisodeProgress(imdbKey || lib?.movie.imdb_id || '', season, episode, tmdbKey);
        if (!active || !epRec || epRec.isCompleted || epRec.positionMs < 10000) return;
        resumeSecRef.current = Math.floor(epRec.positionMs / 1000);
      } else if (lib?.libraryState === 'watching' && lib.activePositionMs >= 10000) {
        resumeSecRef.current = Math.floor(lib.activePositionMs / 1000);
      }
      const el = videoRef.current;
      if (el && el.duration && Number.isFinite(el.duration) && resumeSecRef.current > 5 && el.duration > resumeSecRef.current) {
        el.currentTime = resumeSecRef.current;
        didInitialSeekRef.current = true;
      }
    });
    return () => {
      active = false;
    };
  }, [movie, id, mediaType, season, episode, navState.initialPositionSec]);

  const effectiveImdb = movie?.imdb_id || (id.startsWith('tt') ? id : '');

  const resolveAndRank = useCallback(
    async (refresh = false) => {
      if (!effectiveImdb) {
        setLoadingStreams(false);
        setStreamError('Missing IMDb identifier for stream lookup.');
        return;
      }
      setLoadingStreams(true);
      if (!activeStreamRef.current) {
        setStreamError(null);
        setNotice(null);
      }
      triedUrlsRef.current.clear();
      setStatusMessage('Searching providers for best stream…');

      streamAbortRef.current?.abort();
      const controller = new AbortController();
      streamAbortRef.current = controller;
      try {
        let tvdbSeason: number | undefined;
        let tvdbEpisode: number | undefined;
        let anilistId: number | undefined;
        let malId: number | undefined;
        let animeEpisode: number | undefined;
        const genres = movie?.genres || [];
        const isAnime =
          genres.some((g) => g.name.toLowerCase() === 'anime' || g.slug.toLowerCase() === 'anime') ||
          (genres.some((g) => g.name.toLowerCase() === 'animation' || g.slug.toLowerCase() === 'animation') &&
            movie?.original_language?.toLowerCase() === 'ja');

        if (mediaType === 'tv' && season && episode && movie?.tmdb_id && isAnime) {
          try {
            const seasonData = await apiClient.getTvSeason(movie.tmdb_id, season);
            if (seasonData.anilist_id && seasonData.anilist_id > 0) anilistId = seasonData.anilist_id;
            if (seasonData.mal_id && seasonData.mal_id > 0) malId = seasonData.mal_id;
            const matched = seasonData.episodes.find((ep) => ep.episode_number === episode);
            if (matched?.tvdb_season && matched.tvdb_season > 0) tvdbSeason = matched.tvdb_season;
            if (matched?.tvdb_episode && matched.tvdb_episode > 0) tvdbEpisode = matched.tvdb_episode;
            animeEpisode =
              seasonData.is_continuous && matched?.absolute_episode && matched.absolute_episode > 0
                ? matched.absolute_episode
                : episode;
          } catch {}
        }
        if (streamAbortRef.current !== controller || controller.signal.aborted) return;
        setTvdbRouting({ season: tvdbSeason, episode: tvdbEpisode, anilistId, malId, animeEpisode });

        const res = await apiClient.fetchStreamsSSE(
          {
            imdbId: effectiveImdb,
            mediaType: mediaType as MediaType,
            season,
            episode,
            tvdbSeason,
            tvdbEpisode,
            originalLanguage: movie?.original_language,
            refresh,
          },
          {
            signal: controller.signal,
            onProgress: (p) => {
              if (streamAbortRef.current !== controller || controller.signal.aborted) return;
              if (p.status === 'searching') setStatusMessage(`Checking ${p.provider}…`);
              else if (p.status === 'resolved' && p.count) {
                setStatusMessage(`${p.provider} found ${p.count} streams…`);
              }
            },
          },
        );

        if (streamAbortRef.current !== controller || controller.signal.aborted) return;

        if (!res.streams.length) {
          setRanked({ topStream: null, playableStreams: [], fallbackStreams: [], externalOnlyStreams: [], failedStreams: [] });
          if (!activeStreamRef.current) {
            setActiveStream(null);
            setStreamError('No streams returned for this title.');
          }
          return;
        }

        const result = await rankStreamsForBrowser(res.streams, {
          runtimeMinutes: movie?.runtime,
          signal: controller.signal,
          onProgress: (msg) => {
            if (streamAbortRef.current === controller && !controller.signal.aborted) setStatusMessage(msg);
          },
        });
        if (streamAbortRef.current !== controller || controller.signal.aborted) return;
        setRanked(result);

        if (activeStreamRef.current) {
          if (result.playableStreams.length > 0) {
            setNotice(`${result.playableStreams.length} direct stream${result.playableStreams.length === 1 ? '' : 's'} ready in Switch Stream`);
          }
          return;
        }

        if (result.topStream && !navState.preferEmbedProviderId) {
          triedUrlsRef.current.add(result.topStream.url);
          activeStreamRef.current = result.topStream;
          setActiveStream(result.topStream);
        } else {
          setActiveStream(null);
          if (!navState.preferEmbedProviderId) {
            const hasFallback = result.externalOnlyStreams.length > 0;
            setStreamError(
              hasFallback
                ? 'Only external-player streams are available for this title.'
                : 'No browser-playable streams are available for this title.',
            );
          }
        }
      } catch (err) {
        if (
          streamAbortRef.current !== controller ||
          controller.signal.aborted ||
          (err instanceof DOMException && err.name === 'AbortError')
        ) {
          return;
        }
        if (!activeStreamRef.current) setStreamError(err instanceof Error ? err.message : 'Unable to load streams');
      } finally {
        if (streamAbortRef.current === controller && !controller.signal.aborted) {
          setLoadingStreams(false);
        }
      }
    },
    [effectiveImdb, mediaType, season, episode, movie?.tmdb_id, movie?.genres, movie?.original_language, movie?.runtime, navState.preferEmbedProviderId],
  );

  useEffect(() => {
    let active = true;
    apiClient
      .getDomainConfig()
      .then((cfg) => {
        if (active && cfg.embed_providers?.length) setEmbedProviders(cfg.embed_providers);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    resolveAndRank(false);
    return () => {
      streamAbortRef.current?.abort();
    };
  }, [resolveAndRank]);

  useEffect(() => {
    if (!effectiveImdb) return;
    let active = true;
    setLoadingSubtitles(true);
    setSubtitles([]);
    setSelectedSub(null);
    setExternalSubActive(false);
    shouldEnableExternalRef.current = false;

    apiClient
      .getSubtitles(mediaType as MediaType, effectiveImdb, { season, episode })
      .then((tracks) => {
        if (!active) return;
        setSubtitles(tracks);
        const pref = normalizeSubtitleLanguage(loadSettings().preferredSubtitleLang).toLowerCase();
        const match = tracks.find((t) => t.language.toLowerCase() === pref) || null;
        if (match) {
          setSubLangFilter(match.language);
          shouldEnableExternalRef.current = true;
          setSelectedSub(match);
        } else {
          setSubLangFilter('All');
        }
      })
      .catch(() => {})
      .finally(() => {
        if (active) setLoadingSubtitles(false);
      });

    return () => {
      active = false;
    };
  }, [effectiveImdb, mediaType, season, episode]);

  useEffect(() => {
    let active = true;
    let createdUrl: string | null = null;

    if (!selectedSub) {
      setSubVttUrl(null);
      subRawTextRef.current = null;
      return;
    }

    const cachedRaw = subRawTextRef.current?.url === selectedSub.url ? subRawTextRef.current.rawText : undefined;
    fetchSubtitleAsVttUrl(selectedSub.url, subDelay, cachedRaw)
      .then(({ blobUrl, rawText }) => {
        if (!active) {
          URL.revokeObjectURL(blobUrl);
          return;
        }
        subRawTextRef.current = { url: selectedSub.url, rawText };
        createdUrl = blobUrl;
        setSubVttUrl(blobUrl);
      })
      .catch(() => {
        if (active) setSubVttUrl(null);
      });

    return () => {
      active = false;
      if (createdUrl) URL.revokeObjectURL(createdUrl);
    };
  }, [selectedSub, subDelay]);

  const ensureMediaOnce = useCallback(async (): Promise<string | null> => {
    if (!movie) return null;
    if (ensuredMediaRef.current?.sessionKey === playbackSessionKey) return ensuredMediaRef.current.mediaKey;
    const mediaKey = await storage.ensureMediaItem(movie, {
      season,
      episode,
      seasons: seriesMetaRef.current.seasons,
      seriesStatus: seriesMetaRef.current.seriesStatus,
      isOngoing: seriesMetaRef.current.isOngoing,
    });
    ensuredMediaRef.current = { sessionKey: playbackSessionKey, mediaKey };
    return mediaKey;
  }, [movie, playbackSessionKey, season, episode]);

  const persistProgress = useCallback(
    async (completed = false) => {
      if (!movie) return;
      const el = videoRef.current;
      const durSec = el && el.duration && Number.isFinite(el.duration) ? el.duration : durationSecRef.current;
      if (!durSec || Number.isNaN(durSec)) return;
      const rawPosSec =
        el && Number.isFinite(el.currentTime) && (didInitialSeekRef.current || resumeSecRef.current <= 5)
          ? el.currentTime
          : resumeSecRef.current;
      const posMs = Math.round(rawPosSec * 1000);
      const durMs = Math.round(durSec * 1000);
      if (posMs < 5000 && !completed) return;

      const mediaKey = await ensureMediaOnce();
      if (!mediaKey) return;

      const update = { mediaKey, season, episode, positionMs: posMs, durationMs: durMs };
      if (completed || posMs / durMs >= 0.92) await storage.markCompleted(update);
      else await storage.saveContinueWatching(update);
    },
    [movie, season, episode, ensureMediaOnce],
  );

  useEffect(() => {
    const onPageHide = () => {
      persistProgress(false);
    };
    window.addEventListener('pagehide', onPageHide);
    return () => {
      window.removeEventListener('pagehide', onPageHide);
      persistProgress(false);
    };
  }, [persistProgress]);

  useEffect(() => {
    if (mediaType !== 'tv' || !movie?.tmdb_id || seasons.length > 0) return;
    apiClient
      .getMovieDetails('tv', movie.tmdb_id)
      .then((extra) => {
        if (extra.seasons?.length) setSeasons(extra.seasons);
        seriesMetaRef.current = {
          seasons: extra.seasons?.length ? extra.seasons : seriesMetaRef.current.seasons,
          seriesStatus: extra.status ?? seriesMetaRef.current.seriesStatus,
          isOngoing: extra.is_ongoing ?? seriesMetaRef.current.isOngoing,
        };
        storage.syncSeriesMetadata(movie, {
          seasons: extra.seasons,
          seriesStatus: extra.status,
          isOngoing: extra.is_ongoing,
        });
      })
      .catch(() => {});
  }, [mediaType, movie, seasons.length]);

  const loadDrawerSeason = useCallback(
    async (targetSeason: number) => {
      if (mediaType !== 'tv' || !movie?.tmdb_id) return;
      setDrawerSeasonNum(targetSeason);
      storage.getShowEpisodeProgressMap(effectiveImdb, movie.tmdb_id).then(setDrawerEpProgress);
      if (seasonCache[targetSeason]) return;
      setLoadingDrawerSeason(true);
      try {
        const res = await apiClient.getTvSeason(movie.tmdb_id, targetSeason);
        setSeasonCache((prev) => ({ ...prev, [targetSeason]: res }));
      } finally {
        setLoadingDrawerSeason(false);
      }
    },
    [mediaType, movie?.tmdb_id, effectiveImdb, seasonCache],
  );

  useEffect(() => {
    if (panel === 'episodes' && mediaType === 'tv') {
      loadDrawerSeason(drawerSeasonNum);
    }
  }, [panel, mediaType, drawerSeasonNum, loadDrawerSeason]);

  const syncTextTracks = useCallback(() => {
    const el = videoRef.current;
    if (!el) return;
    const extTrack = extTrackRef.current?.track || null;
    const nextEmbedded: EmbeddedSubtitleOption[] = [];
    let nextExtActive = false;

    for (let i = 0; i < el.textTracks.length; i++) {
      const t = el.textTracks[i];
      if (t.kind !== 'subtitles' && t.kind !== 'captions') continue;
      if (extTrack && t === extTrack) {
        nextExtActive = t.mode === 'showing';
        continue;
      }
      const normLang = normalizeSubtitleLanguage(t.language);
      nextEmbedded.push({
        id: `embedded-${i}`,
        label: t.label || normLang || `Track ${nextEmbedded.length + 1}`,
        language: t.language ? normLang : '',
        active: t.mode === 'showing',
      });
    }

    setEmbeddedSubTracks(nextEmbedded);
    setExternalSubActive(nextExtActive);
    shouldEnableExternalRef.current = nextExtActive;
  }, []);

  const applyExternalTrackMode = useCallback(() => {
    const el = videoRef.current;
    const extTrack = extTrackRef.current?.track || null;
    if (!el || !extTrack) return;
    const enable = shouldEnableExternalRef.current;
    if (enable) {
      for (let i = 0; i < el.textTracks.length; i++) {
        const t = el.textTracks[i];
        if (t !== extTrack && (t.kind === 'subtitles' || t.kind === 'captions')) t.mode = 'disabled';
      }
      extTrack.mode = 'showing';
    } else {
      extTrack.mode = 'disabled';
    }
    syncTextTracks();
  }, [syncTextTracks]);

  useEffect(() => {
    if (!subVttUrl) return;
    applyExternalTrackMode();
  }, [subVttUrl, activeStream, applyExternalTrackMode]);

  useEffect(() => {
    const el = videoRef.current;
    const list = el?.textTracks;
    const engine = hlsAdapterRef.current?.engine;
    const onTextTrackChange = () => syncTextTracks();

    if (list) {
      list.addEventListener('change', onTextTrackChange);
      list.addEventListener('addtrack', onTextTrackChange);
      list.addEventListener('removetrack', onTextTrackChange);
    }
    if (engine) {
      engine.on(Hls.Events.SUBTITLE_TRACKS_UPDATED, onTextTrackChange);
      engine.on(Hls.Events.SUBTITLE_TRACK_SWITCH, onTextTrackChange);
    }
    syncTextTracks();

    return () => {
      if (list) {
        list.removeEventListener('change', onTextTrackChange);
        list.removeEventListener('addtrack', onTextTrackChange);
        list.removeEventListener('removetrack', onTextTrackChange);
      }
      if (engine) {
        engine.off(Hls.Events.SUBTITLE_TRACKS_UPDATED, onTextTrackChange);
        engine.off(Hls.Events.SUBTITLE_TRACK_SWITCH, onTextTrackChange);
      }
    };
  }, [activeStream, subVttUrl, syncTextTracks]);

  function handleDisableSubtitles() {
    const el = videoRef.current;
    shouldEnableExternalRef.current = false;
    if (el) {
      for (let i = 0; i < el.textTracks.length; i++) {
        const t = el.textTracks[i];
        if (t.kind === 'subtitles' || t.kind === 'captions') t.mode = 'disabled';
      }
    }
    syncTextTracks();
  }

  function handleSelectEmbeddedSub(idStr: string) {
    const idx = Number(idStr.replace('embedded-', ''));
    const el = videoRef.current;
    if (!el || Number.isNaN(idx)) return;
    shouldEnableExternalRef.current = false;
    for (let i = 0; i < el.textTracks.length; i++) {
      const t = el.textTracks[i];
      if (t.kind !== 'subtitles' && t.kind !== 'captions') continue;
      t.mode = i === idx ? 'showing' : 'disabled';
    }
    syncTextTracks();
  }

  function handleSelectOpenSub(track: SubtitleTrack) {
    shouldEnableExternalRef.current = true;
    if (selectedSub?.url === track.url && subVttUrl) {
      applyExternalTrackMode();
      return;
    }
    setSelectedSub(track);
  }

  function tryApplyInitialSeek() {
    const el = videoRef.current;
    if (!el || didInitialSeekRef.current) return;
    if (el.duration && Number.isFinite(el.duration)) durationSecRef.current = el.duration;
    if (resumeSecRef.current > 5 && el.duration && Number.isFinite(el.duration) && el.duration > resumeSecRef.current) {
      el.currentTime = resumeSecRef.current;
      didInitialSeekRef.current = true;
    }
  }

  function handleLoadedMetadata() {
    tryApplyInitialSeek();
    syncTextTracks();
    ensureMediaOnce().catch(() => {});
  }

  function handleTimeUpdate() {
    const el = videoRef.current;
    if (!el || !el.duration || !Number.isFinite(el.duration)) return;
    durationSecRef.current = el.duration;
    if (!didInitialSeekRef.current && resumeSecRef.current > 5) {
      tryApplyInitialSeek();
      return;
    }
    if (el.seeking) return;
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
    setStreamError('Browser could not play the available stream formats directly. Open it in an external player below.');
  }

  function selectManualStream(stream: EvaluatedStream) {
    if (!stream.browserCompatible) {
      copyToClipboard(stream.url);
      return;
    }
    if (videoRef.current?.currentTime) resumeSecRef.current = videoRef.current.currentTime;
    if (activeStream && activeStream.kind !== 'embed' && stream.kind === 'embed') persistProgress(false);
    if (stream.kind === 'embed' && stream.embedProviderId) {
      const nextId = stream.embedProviderId;
      const prevAttempt = embedAttemptRef.current;
      if (prevAttempt && prevAttempt.id !== nextId && Date.now() - prevAttempt.at < 15000) {
        setFailedEmbedIds((prev) => (prev.includes(prevAttempt.id) ? prev : [...prev, prevAttempt.id]));
      }
      setFailedEmbedIds((prev) => (prev.includes(nextId) ? prev.filter((id) => id !== nextId) : prev));
      embedAttemptRef.current = { id: nextId, at: Date.now() };
      setTitleLastEmbedId(nextId);
      if (movie) {
        void storage.saveLastEmbedProvider(movie, nextId, {
          season,
          episode,
          seasons: seriesMetaRef.current.seasons,
          seriesStatus: seriesMetaRef.current.seriesStatus,
          isOngoing: seriesMetaRef.current.isOngoing,
        });
      }
    }
    didInitialSeekRef.current = false;
    triedUrlsRef.current.add(stream.url);
    activeStreamRef.current = stream;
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

  async function switchToEpisode(targetSeason: number, targetEpisode: number, explicitPosSec?: number) {
    if (mediaType !== 'tv' || !movie) return;
    await persistProgress(false);
    let initialPositionSec = explicitPosSec ?? 0;
    if (explicitPosSec === undefined) {
      const epRec = await storage.getEpisodeProgress(movie.imdb_id, targetSeason, targetEpisode, movie.tmdb_id);
      if (epRec && !epRec.isCompleted && epRec.positionMs >= 10000) {
        initialPositionSec = Math.floor(epRec.positionMs / 1000);
      }
    }
    const cachedEp = seasonCache[targetSeason]?.episodes.find((ep) => ep.episode_number === targetEpisode);
    didInitialSeekRef.current = false;
    resumeSecRef.current = initialPositionSec;
    setShowUpNext(false);
    setPanel('none');
    navigate(`/play/tv/${movie.imdb_id || movie.tmdb_id}`, {
      replace: true,
      state: {
        ...navState,
        movie,
        seasons: seasons.length ? seasons : navState.seasons,
        season: targetSeason,
        episode: targetEpisode,
        absoluteEpisode: cachedEp?.absolute_episode,
        tvdbSeason: cachedEp?.tvdb_season,
        tvdbEpisode: cachedEp?.tvdb_episode,
        initialPositionSec,
        preferEmbedProviderId: activeStream?.kind === 'embed' ? activeStream.embedProviderId : undefined,
      },
    });
  }

  function goToNextEpisode() {
    if (!season || !episode) return;
    persistProgress(true);
    switchToEpisode(season, episode + 1, 0);
  }

  const availableLanguages = useMemo<SubtitleLanguageOption[]>(() => {
    const counts = new Map<string, number>();
    for (const s of subtitles) {
      if (!s.language) continue;
      counts.set(s.language, (counts.get(s.language) || 0) + 1);
    }
    return Array.from(counts.entries())
      .map(([language, count]) => ({ language, count }))
      .sort((a, b) => b.count - a.count || a.language.localeCompare(b.language));
  }, [subtitles]);

  const visibleSubtitles = useMemo(() => {
    const q = subSearchQuery.trim().toLowerCase();
    return subtitles.filter((s) => {
      if (subLangFilter && subLangFilter !== 'All' && s.language.toLowerCase() !== subLangFilter.toLowerCase()) {
        return false;
      }
      if (q && !s.name.toLowerCase().includes(q) && !s.language.toLowerCase().includes(q)) return false;
      return true;
    });
  }, [subtitles, subLangFilter, subSearchQuery]);

  const subtitlesOff = !externalSubActive && !embeddedSubTracks.some((t) => t.active);

  const headingTitle = movie?.title
    ? mediaType === 'tv' && season && episode
      ? `${movie.title} · S${season} E${episode}`
      : movie.title
    : 'Playback';

  const externalFallbackList = [
    ...(ranked?.externalOnlyStreams || []),
    ...(ranked?.playableStreams.filter((s) => s.kind === 'mkv') || []),
  ];

  useEffect(() => {
    activeStreamRef.current = null;
    setActiveStream(null);
    setRanked(null);
    setStreamError(null);
    setTvdbRouting({});
    setFailedEmbedIds([]);
    setOpenFallbackBatches({});
    embedAttemptRef.current = null;
  }, [routeSessionKey]);

  const seasonMeta = mediaType === 'tv' && season ? seasons.find((s) => s.season_number === season) : undefined;
  const computedContinuousEpisode =
    seasonMeta?.is_continuous && season && episode
      ? seasons
          .filter((s) => s.season_number >= 1 && s.season_number < season)
          .reduce((sum, s) => sum + (s.episode_count || 0), 0) + episode
      : undefined;
  const resolvedAnilistId = tvdbRouting.anilistId ?? seasonMeta?.anilist_id ?? null;
  const resolvedMalId = tvdbRouting.malId ?? seasonMeta?.mal_id ?? null;
  const resolvedAnimeEpisode =
    tvdbRouting.animeEpisode ?? navState.absoluteEpisode ?? computedContinuousEpisode ?? episode;

  const embedBatches = useMemo(
    () =>
      buildEmbedBatches({
        imdbId: effectiveImdb,
        tmdbId: movie?.tmdb_id,
        anilistId: resolvedAnilistId,
        malId: resolvedMalId,
        mediaType: mediaType as MediaType,
        season: tvdbRouting.season ?? navState.tvdbSeason ?? season,
        episode: tvdbRouting.episode ?? navState.tvdbEpisode ?? episode,
        animeEpisode: resolvedAnimeEpisode,
        genres: movie?.genres,
        originalLanguage: movie?.original_language,
        failedEmbedIds,
        providers: embedProviders,
      }),
    [
      effectiveImdb,
      movie?.tmdb_id,
      resolvedAnilistId,
      resolvedMalId,
      resolvedAnimeEpisode,
      movie?.genres,
      movie?.original_language,
      mediaType,
      season,
      episode,
      navState.tvdbSeason,
      navState.tvdbEpisode,
      tvdbRouting,
      embedProviders,
      failedEmbedIds,
    ],
  );

  const embedStreams = useMemo(() => embedBatches.flatMap((b) => b.streams), [embedBatches]);

  useEffect(() => {
    if (activeStream) return;
    const targetId = navState.preferEmbedProviderId || (!loadingStreams && titleLastEmbedLoaded ? titleLastEmbedId : null);
    if (!targetId || didAutoSelectEmbedRef.current === playbackSessionKey) return;
    const match = embedStreams.find((s) => s.embedProviderId === targetId);
    if (!match) return;
    didAutoSelectEmbedRef.current = playbackSessionKey;
    if (match.embedProviderId) embedAttemptRef.current = { id: match.embedProviderId, at: Date.now() };
    activeStreamRef.current = match;
    setStreamError(null);
    setNotice(`Resumed with ${match.provider}`);
    setActiveStream(match);
  }, [
    loadingStreams,
    activeStream,
    embedStreams,
    titleLastEmbedLoaded,
    titleLastEmbedId,
    navState.preferEmbedProviderId,
    playbackSessionKey,
  ]);

  const canAutoHideHeader = Boolean(activeStream && activeStream.kind !== 'embed' && !loadingStreams && panel === 'none');

  const setHeaderHidden = useCallback((hidden: boolean) => {
    chromeHeaderRef.current?.setAttribute('data-hidden', hidden ? 'true' : 'false');
  }, []);

  const revealChrome = useCallback(() => {
    setHeaderHidden(false);
    if (chromeTimerRef.current !== null) {
      window.clearTimeout(chromeTimerRef.current);
      chromeTimerRef.current = null;
    }
    if (!canAutoHideHeader) return;
    chromeTimerRef.current = window.setTimeout(() => {
      setHeaderHidden(true);
      chromeTimerRef.current = null;
    }, 3500);
  }, [canAutoHideHeader, setHeaderHidden]);

  useEffect(() => {
    if (!canAutoHideHeader) {
      if (chromeTimerRef.current !== null) {
        window.clearTimeout(chromeTimerRef.current);
        chromeTimerRef.current = null;
      }
      setHeaderHidden(false);
      return;
    }
    revealChrome();
    return () => {
      if (chromeTimerRef.current !== null) {
        window.clearTimeout(chromeTimerRef.current);
        chromeTimerRef.current = null;
      }
    };
  }, [canAutoHideHeader, activeStream?.url, revealChrome, setHeaderHidden]);

  return (
    <div
      onPointerDown={revealChrome}
      onKeyDown={revealChrome}
      className="fixed inset-0 h-dvh z-50 bg-[#07080B] text-white flex flex-col pt-[env(safe-area-inset-top)] pb-[env(safe-area-inset-bottom)] pl-[env(safe-area-inset-left)] pr-[env(safe-area-inset-right)]"
      style={{ '--ezmv-sub-size': `${subSize}px` } as CSSProperties}
    >
      <div
        ref={chromeHeaderRef}
        data-autohide={canAutoHideHeader ? 'true' : 'false'}
        data-hidden="false"
        className="player-chrome relative flex-1 min-h-0 flex flex-col overflow-hidden"
      >
      <header
        className={`${canAutoHideHeader ? 'player-header-auto' : ''} min-h-[52px] sm:h-14 [@media(max-height:500px)]:h-11 px-3 sm:px-6 bg-[#0E1015]/95 border-b border-[#1C1D24] flex items-center justify-between gap-2 sm:gap-4 shrink-0 transition-[opacity,transform] duration-200`}
      >
        <div className="flex items-center gap-2 sm:gap-3 min-w-0">
          <button
            type="button"
            onClick={() => {
              void persistProgress(false);
              navigate(-1);
            }}
            aria-label="Exit player"
            className="flex h-10 w-10 [@media(max-height:480px)]:h-9 [@media(max-height:480px)]:w-9 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#252730] text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white active:scale-[0.95] cursor-pointer"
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

        <div className="flex items-center gap-1.5 sm:gap-2 shrink-0">
          {mediaType === 'tv' && (
            <button
              type="button"
              aria-label="Episodes"
              onClick={() => togglePanel('episodes')}
              className={`inline-flex h-10 w-10 sm:h-auto sm:w-auto items-center justify-center gap-1.5 rounded-lg border sm:px-3 sm:py-1.5 text-xs font-semibold active:scale-[0.95] cursor-pointer ${
                panel === 'episodes'
                  ? 'bg-[#E50914] border-[#E50914] text-white'
                  : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
              }`}
            >
              <ListVideo className="h-4 w-4" />
              <span className="hidden sm:inline">Episodes</span>
            </button>
          )}

          {activeStream?.kind === 'embed' ? (
            <button
              type="button"
              aria-label={allowEmbedPopups ? 'Block embed popups' : 'Allow embed popups'}
              onClick={() => setAllowEmbedPopups((prev) => !prev)}
              title="Blocks embed popups by default. Toggle to allow popups if the player refuses sandbox."
              className={`inline-flex h-10 w-10 sm:h-auto sm:w-auto items-center justify-center gap-1.5 rounded-lg border sm:px-3 sm:py-1.5 text-xs font-semibold active:scale-[0.95] cursor-pointer ${
                allowEmbedPopups
                  ? 'bg-[#131418] border-[#252730] text-amber-300 hover:text-white'
                  : 'bg-[#131418] border-[#252730] text-emerald-400 hover:text-white'
              }`}
            >
              {allowEmbedPopups ? <ShieldOff className="h-4 w-4" /> : <Shield className="h-4 w-4" />}
              <span className="hidden sm:inline">{allowEmbedPopups ? 'Popups Allowed' : 'Popups Blocked'}</span>
            </button>
          ) : (
            <button
              type="button"
              aria-label="Subtitles"
              onClick={() => togglePanel('subtitles')}
              className={`inline-flex h-10 w-10 sm:h-auto sm:w-auto items-center justify-center gap-1.5 rounded-lg border sm:px-3 sm:py-1.5 text-xs font-semibold active:scale-[0.95] cursor-pointer ${
                panel === 'subtitles'
                  ? 'bg-[#E50914] border-[#E50914] text-white'
                  : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
              }`}
            >
              <Captions className="h-4 w-4" />
              <span className="hidden sm:inline">Subtitles</span>
            </button>
          )}

          <button
            type="button"
            aria-label="Switch Stream"
            onClick={() => togglePanel('sources')}
            className={`inline-flex h-10 w-10 sm:h-auto sm:w-auto items-center justify-center gap-1.5 rounded-lg border sm:px-3 sm:py-1.5 text-xs font-semibold active:scale-[0.95] cursor-pointer ${
              panel === 'sources'
                ? 'bg-[#E50914] border-[#E50914] text-white'
                : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
            }`}
          >
            {loadingStreams && activeStream ? (
              <Loader2 className="h-4 w-4 animate-spin text-[#E50914]" />
            ) : (
              <Layers className="h-4 w-4" />
            )}
            <span className="hidden sm:inline">Switch Stream</span>
            {!loadingStreams && activeStream?.kind === 'embed' && (ranked?.playableStreams.length ?? 0) > 0 && (
              <span className="hidden sm:inline rounded bg-emerald-500/20 px-1.5 py-0.5 text-[10px] font-bold text-emerald-300 tabular-nums">
                {ranked?.playableStreams.length}
              </span>
            )}
          </button>
        </div>
      </header>

      <div className="relative flex-1 min-h-0 overflow-hidden flex items-center justify-center bg-black">
        {canAutoHideHeader && (
          <button
            type="button"
            aria-label="Show player controls"
            onClick={revealChrome}
            className="player-reveal-hit md:hidden [@media(max-height:500px)]:block absolute top-0 inset-x-0 h-12 z-20 bg-transparent cursor-pointer"
          />
        )}
        {activeStream ? (
          <div className="relative w-full h-full flex items-center justify-center">
            {activeStream.kind === 'embed' ? (
              <iframe
                key={`${activeStream.url}:${allowEmbedPopups}`}
                src={activeStream.url}
                title={headingTitle}
                allow="autoplay; fullscreen; encrypted-media; picture-in-picture"
                allowFullScreen
                referrerPolicy="no-referrer"
                sandbox={allowEmbedPopups ? undefined : 'allow-scripts allow-same-origin allow-presentation allow-forms'}
                onError={() => {
                  const idToDemote = activeStream.embedProviderId;
                  if (idToDemote) setFailedEmbedIds((prev) => (prev.includes(idToDemote) ? prev : [...prev, idToDemote]));
                  setNotice(`${activeStream.provider} failed to load — try another embed`);
                }}
                className="w-full h-full border-0 bg-black"
              />
            ) : (
              <VideoPlayer poster={movie?.backdrop_path || movie?.poster_path || ''}>
                <VideoSkin className="w-full h-full max-h-full">
                  {activeStream.kind === 'hls' ? (
                    <HlsJsVideo
                      key={activeStream.url}
                      ref={videoRef}
                      mediaRef={hlsAdapterRef}
                      src={activeStream.url}
                      autoPlay
                      playsInline
                      preload="auto"
                      onLoadedMetadata={handleLoadedMetadata}
                      onDurationChange={tryApplyInitialSeek}
                      onCanPlay={tryApplyInitialSeek}
                      onTimeUpdate={handleTimeUpdate}
                      onPause={() => persistProgress(false)}
                      onEnded={() => persistProgress(true)}
                      onError={handlePlaybackError}
                    >
                      {subVttUrl && selectedSub && (
                        <track
                          ref={extTrackRef}
                          data-ezmv-external="true"
                          key={subVttUrl}
                          kind="subtitles"
                          src={subVttUrl}
                          srcLang={selectedSub.language}
                          label={selectedSub.name || selectedSub.language}
                          onLoad={applyExternalTrackMode}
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
                      onDurationChange={tryApplyInitialSeek}
                      onCanPlay={tryApplyInitialSeek}
                      onTimeUpdate={handleTimeUpdate}
                      onPause={() => persistProgress(false)}
                      onEnded={() => persistProgress(true)}
                      onError={handlePlaybackError}
                    >
                      {subVttUrl && selectedSub && (
                        <track
                          ref={extTrackRef}
                          data-ezmv-external="true"
                          key={subVttUrl}
                          kind="subtitles"
                          src={subVttUrl}
                          srcLang={selectedSub.language}
                          label={selectedSub.name || selectedSub.language}
                          onLoad={applyExternalTrackMode}
                        />
                      )}
                    </Video>
                  )}
                </VideoSkin>
              </VideoPlayer>
            )}

            {notice && (
              <div className="pointer-events-none absolute top-3 sm:top-4 left-1/2 -translate-x-1/2 max-w-[calc(100%-2rem)] truncate rounded-full bg-[#131418]/90 border border-[#30323E] px-4 py-1.5 text-xs font-medium text-[#E0E0E6]">
                {notice}
              </div>
            )}

            {showUpNext && mediaType === 'tv' && season && episode && (
              <div className="absolute bottom-20 left-3 right-3 sm:left-auto sm:right-6 z-20 max-w-sm ml-auto rounded-xl bg-[#131418]/95 border border-[#30323E] p-3.5 flex items-center justify-between gap-3">
                <div className="text-xs min-w-0">
                  <div className="font-bold text-white">Up Next</div>
                  <div className="truncate text-[#9E9EA7]">
                    Season {season} · Episode {episode + 1}
                  </div>
                </div>
                <button
                  type="button"
                  onClick={goToNextEpisode}
                  className="inline-flex min-h-[40px] shrink-0 items-center gap-1.5 rounded-lg bg-[#E50914] px-3.5 py-2 text-xs font-bold text-white hover:bg-[#FF3B30] active:scale-[0.97] cursor-pointer"
                >
                  <SkipForward className="h-3.5 w-3.5" />
                  <span>Play Next</span>
                </button>
              </div>
            )}
          </div>
        ) : loadingStreams && embedBatches.length === 0 ? (
          <div className="flex flex-col items-center gap-3 text-center px-6">
            <Loader2 className="h-8 w-8 animate-spin text-[#E50914]" />
            <div className="text-sm font-semibold text-white">{statusMessage}</div>
          </div>
        ) : (
          <div className="max-w-lg w-full max-h-[calc(100%-1.5rem)] overflow-y-auto mx-3 sm:mx-4 my-3 rounded-2xl bg-[#131418] border border-[#252730] p-5 sm:p-7 space-y-5 text-center scrollbar-thin">
            {loadingStreams ? (
              <div className="space-y-1.5">
                <div className="inline-flex items-center justify-center gap-2 text-sm font-semibold text-white">
                  <Loader2 className="h-4 w-4 animate-spin text-[#E50914]" />
                  <span>{statusMessage}</span>
                </div>
                <p className="text-xs text-[#9E9EA7]">
                  Start watching right away with an embedded player below while direct streams load in the background.
                </p>
              </div>
            ) : (
              <>
                <h2 className="text-xl font-bold text-white">
                  {externalFallbackList.length > 0 ? 'External Player Needed' : 'No Playable Streams'}
                </h2>
                <p className="text-sm text-[#9E9EA7]">
                  {streamError || 'No browser-playable streams are available for this title.'}
                </p>
              </>
            )}
            {embedBatches.length > 0 && (
              <div className="space-y-3 text-left">
                <div className="text-xs font-semibold text-[#9E9EA7]">Web Embeds ({embedStreams.length})</div>
                <EmbedAdBlockTip />
                <div className="space-y-2">
                  {embedBatches.map((batch) => {
                    const isOpen = openFallbackBatches[batch.id] ?? batch.defaultOpen;
                    return (
                      <div key={batch.id} className="rounded-xl border border-[#1C1D24] bg-[#0D0E12] overflow-hidden">
                        <button
                          type="button"
                          aria-expanded={isOpen}
                          onClick={() => setOpenFallbackBatches((prev) => ({ ...prev, [batch.id]: !isOpen }))}
                          className="w-full px-3 py-2 flex items-center justify-between gap-2 text-left hover:bg-[#131418] transition-colors cursor-pointer"
                        >
                          <span className="flex items-center gap-1.5 min-w-0">
                            {isOpen ? (
                              <ChevronDown className="h-3.5 w-3.5 text-[#9E9EA7] shrink-0" />
                            ) : (
                              <ChevronRight className="h-3.5 w-3.5 text-[#9E9EA7] shrink-0" />
                            )}
                            <span className="text-xs font-bold text-white uppercase tracking-wide">{batch.label}</span>
                            <span className="rounded bg-[#1C1D24] px-1.5 py-0.5 text-[10px] font-semibold text-[#9E9EA7] tabular-nums">
                              {batch.streams.length}
                            </span>
                            <span className="hidden sm:inline text-[11px] text-[#6E717E] truncate">· {batch.subtitle}</span>
                          </span>
                        </button>
                        {isOpen && (
                          <div className="p-2 pt-0 grid grid-cols-1 sm:grid-cols-2 gap-2">
                            {batch.streams.map((s) => (
                              <button
                                key={s.url}
                                type="button"
                                onClick={() => selectManualStream(s)}
                                className={`inline-flex min-h-[44px] sm:min-h-0 items-center justify-between gap-2 rounded-xl px-3 py-2.5 text-xs font-bold text-white active:scale-[0.97] cursor-pointer ${
                                  s.isFailed
                                    ? 'bg-[#1C1D24] text-[#9E9EA7] hover:bg-[#252730]'
                                    : batch.id === 'recommended'
                                      ? 'bg-[#E50914] hover:bg-[#FF3B30]'
                                      : 'bg-[#1C1D24] hover:bg-[#252730]'
                                }`}
                              >
                                <span className="flex items-center gap-1.5 min-w-0">
                                  <Play className="h-3.5 w-3.5 fill-current shrink-0" />
                                  <span className="truncate">{s.provider}</span>
                                </span>
                                {s.embedRecommendReason && (
                                  <span className="rounded bg-black/30 px-1.5 py-0.5 text-[10px] font-semibold text-white/90 shrink-0">
                                    {s.embedRecommendReason}
                                  </span>
                                )}
                              </button>
                            ))}
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
              </div>
            )}
            {!loadingStreams && externalFallbackList.length > 0 && (
              <>
                <label className="block space-y-2 text-left">
                  <span className="block text-sm font-semibold text-[#9E9EA7]">Preferred External Player</span>
                  <ExternalPlayerSelect
                    value={externalPlayer}
                    onChange={handleExternalPlayerChange}
                    className="w-full h-11 rounded-xl bg-[#1C1D24] border border-[#252730] px-3.5 text-base sm:text-sm font-semibold text-white cursor-pointer"
                  />
                </label>
                <div className="flex flex-col gap-3 text-left">
                  {externalFallbackList.slice(0, 3).map((s) => (
                    <div
                      key={s.url}
                      className="rounded-xl bg-[#1C1D24] border border-[#252730] p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3"
                    >
                      <div className="min-w-0">
                        <div className="truncate text-sm font-bold text-white">
                          {s.quality} · {s.provider}
                        </div>
                        <div className="truncate text-xs text-[#9E9EA7] mt-0.5">
                          {s.incompatibilityReason || s.kind.toUpperCase()}
                        </div>
                      </div>
                      <div className="flex items-center gap-2 shrink-0">
                        <ExternalPlayerTrigger
                          stream={s}
                          player={externalPlayer}
                          title={headingTitle}
                          className="inline-flex min-h-[42px] sm:min-h-0 flex-1 sm:flex-none justify-center items-center gap-1.5 rounded-lg bg-[#E50914] hover:bg-[#FF3B30] px-3.5 py-2 text-xs sm:text-sm font-semibold text-white cursor-pointer"
                        />
                        <button
                          type="button"
                          onClick={() => copyToClipboard(s.url)}
                          className="inline-flex min-h-[42px] sm:min-h-0 items-center justify-center gap-1.5 rounded-lg bg-[#252730] px-3.5 py-2 text-xs sm:text-sm font-semibold text-white cursor-pointer"
                        >
                          {copiedUrl === s.url ? <Check className="h-3.5 w-3.5 text-emerald-400" /> : <Copy className="h-3.5 w-3.5" />}
                          <span>{copiedUrl === s.url ? 'Copied' : 'Copy'}</span>
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              </>
            )}
            {!loadingStreams && (
              <button
                type="button"
                onClick={() => resolveAndRank(true)}
                className="inline-flex min-h-[44px] items-center gap-2 rounded-xl bg-[#1C1D24] border border-[#30323E] px-5 py-2.5 text-sm font-semibold text-white hover:bg-[#252730] active:scale-[0.98] cursor-pointer"
              >
                <RefreshCw className="h-4 w-4" />
                <span>Retry Search</span>
              </button>
            )}
          </div>
        )}

        <PlayerDrawers
          panel={panel}
          renderedPanel={renderedPanel}
          onClose={() => setPanel('none')}
          ranked={ranked}
          loadingStreams={loadingStreams}
          statusMessage={statusMessage}
          embedStreams={embedStreams}
          embedBatches={embedBatches}
          activeStream={activeStream}
          copiedUrl={copiedUrl}
          mediaTitle={headingTitle}
          externalPlayer={externalPlayer}
          onExternalPlayerChange={handleExternalPlayerChange}
          onSelectStream={selectManualStream}
          onRefreshStreams={() => resolveAndRank(true)}
          onCopyUrl={copyToClipboard}
          availableLanguages={availableLanguages}
          totalOpenSubtitlesCount={subtitles.length}
          embeddedSubTracks={embeddedSubTracks}
          visibleSubtitles={visibleSubtitles}
          loadingSubtitles={loadingSubtitles}
          selectedSub={selectedSub}
          externalSubActive={externalSubActive}
          subtitlesOff={subtitlesOff}
          subLangFilter={subLangFilter}
          subSearchQuery={subSearchQuery}
          subDelay={subDelay}
          subSize={subSize}
          onSubLangFilter={setSubLangFilter}
          onSubSearchQuery={setSubSearchQuery}
          onDisableSubtitles={handleDisableSubtitles}
          onSelectEmbeddedSub={handleSelectEmbeddedSub}
          onSelectSub={handleSelectOpenSub}
          onSubDelayChange={setSubDelay}
          onSubSizeChange={setSubSize}
          isTv={mediaType === 'tv'}
          currentSeason={season}
          currentEpisode={episode}
          seasons={seasons}
          drawerSeasonNum={drawerSeasonNum}
          drawerSeason={seasonCache[drawerSeasonNum] || null}
          loadingSeason={loadingDrawerSeason}
          episodeProgress={drawerEpProgress}
          onSelectDrawerSeason={loadDrawerSeason}
          onSelectEpisode={(sNum, ep: TvEpisodeSummary) => switchToEpisode(sNum, ep.episode_number)}
        />
      </div>
      </div>
    </div>
  );
}
