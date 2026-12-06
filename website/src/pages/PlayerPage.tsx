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
  Copy,
  ExternalLink,
  Layers,
  ListVideo,
  Loader2,
  RefreshCw,
  SkipForward,
  Volume2,
} from 'lucide-react';
import type {
  EpisodeProgressRecord,
  EvaluatedStream,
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
import { loadSettings } from '../lib/settings';
import { storage, toMovieSummary } from '../lib/storage';
import { buildExternalPlayerUrls, rankStreamsForBrowser } from '../lib/streamRanker';
import { fetchSubtitleAsVttUrl, normalizeSubtitleLanguage } from '../lib/subtitles';
import {
  PlayerDrawers,
  type AudioTrackOption,
  type EmbeddedSubtitleOption,
  type PlayerPanel,
  type SubtitleLanguageOption,
} from '../components/PlayerDrawers';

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

  const [panel, setPanel] = useState<PlayerPanel>(navState.openManualPicker ? 'sources' : 'none');
  const [renderedPanel, setRenderedPanel] = useState<Exclude<PlayerPanel, 'none'>>(
    navState.openManualPicker ? 'sources' : 'sources',
  );

  const [audioTracks, setAudioTracks] = useState<AudioTrackOption[]>([]);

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
  const [subRawText, setSubRawText] = useState<string>('');
  const [subDelay, setSubDelay] = useState<number>(() => loadSettings().subtitleDelaySeconds);
  const [subSize, setSubSize] = useState<number>(() => loadSettings().subtitleFontSize);

  const [showUpNext, setShowUpNext] = useState(false);

  const videoRef = useRef<HTMLVideoElement | null>(null);
  const hlsAdapterRef = useRef<HlsJsAdapter | null>(null);
  const extTrackRef = useRef<HTMLTrackElement | null>(null);
  const shouldEnableExternalRef = useRef(false);
  const resumeSecRef = useRef<number>(navState.initialPositionSec || 0);
  const didInitialSeekRef = useRef(false);
  const lastSaveTimeRef = useRef(0);
  const triedUrlsRef = useRef<Set<string>>(new Set());
  const ensuredMediaRef = useRef<{ sessionKey: string; mediaKey: string } | null>(null);
  const seriesMetaRef = useRef({
    seasons: navState.seasons,
    seriesStatus: navState.seriesStatus,
    isOngoing: navState.isOngoing,
  });
  const playbackSessionKey = `${mediaType}:${movie?.imdb_id || movie?.tmdb_id || id}:${season ?? 0}:${episode ?? 0}`;

  function togglePanel(target: Exclude<PlayerPanel, 'none'>) {
    const next = panel === target ? 'none' : target;
    if (next !== 'none') setRenderedPanel(next);
    setPanel(next);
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
    didInitialSeekRef.current = false;
    setShowUpNext(false);
    setAudioTracks([]);
    if (season) setDrawerSeasonNum(season);
  }, [season, episode, navState.initialPositionSec]);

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
      const el = videoRef.current;
      if (!movie || !el || !el.duration || Number.isNaN(el.duration)) return;
      const posMs = Math.round(el.currentTime * 1000);
      const durMs = Math.round(el.duration * 1000);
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
    return () => {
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

  const syncAudioTracks = useCallback(() => {
    const engine = hlsAdapterRef.current?.engine;
    if (engine && Array.isArray(engine.audioTracks) && engine.audioTracks.length > 0) {
      setAudioTracks(
        engine.audioTracks.map((t, idx) => ({
          id: String(t.id ?? idx),
          label: t.name || t.lang || `Track ${idx + 1}`,
          language: t.lang || '',
          active: (t.id ?? idx) === engine.audioTrack,
        })),
      );
      return;
    }

    const nativeList = (videoRef.current as (HTMLVideoElement & { audioTracks?: ArrayLike<{ id: string; label: string; language: string; enabled: boolean }> }) | null)?.audioTracks;
    if (nativeList && nativeList.length > 0) {
      const parsed: AudioTrackOption[] = [];
      for (let i = 0; i < nativeList.length; i++) {
        const t = nativeList[i];
        parsed.push({
          id: t.id || String(i),
          label: t.label || t.language || `Audio ${i + 1}`,
          language: t.language || '',
          active: Boolean(t.enabled),
        });
      }
      setAudioTracks(parsed);
      return;
    }
    setAudioTracks([]);
  }, []);

  useEffect(() => {
    const adapter = hlsAdapterRef.current;
    const engine = adapter?.engine;
    if (!engine) return;
    const onUpdate = () => syncAudioTracks();
    engine.on(Hls.Events.AUDIO_TRACKS_UPDATED, onUpdate);
    engine.on(Hls.Events.AUDIO_TRACK_SWITCHED, onUpdate);
    syncAudioTracks();
    return () => {
      engine.off(Hls.Events.AUDIO_TRACKS_UPDATED, onUpdate);
      engine.off(Hls.Events.AUDIO_TRACK_SWITCHED, onUpdate);
    };
  }, [activeStream, syncAudioTracks]);

  function handleSelectAudioTrack(idStr: string) {
    const engine = hlsAdapterRef.current?.engine;
    if (engine && Array.isArray(engine.audioTracks)) {
      const targetId = Number(idStr);
      if (!Number.isNaN(targetId)) engine.audioTrack = targetId;
      syncAudioTracks();
      setNotice('Audio track switched');
      setTimeout(() => setNotice(null), 2000);
      return;
    }
    const nativeList = (videoRef.current as (HTMLVideoElement & { audioTracks?: ArrayLike<{ id: string; enabled: boolean }> }) | null)?.audioTracks;
    if (nativeList) {
      for (let i = 0; i < nativeList.length; i++) {
        nativeList[i].enabled = (nativeList[i].id || String(i)) === idStr;
      }
      syncAudioTracks();
    }
  }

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

  function handleLoadedMetadata() {
    const el = videoRef.current;
    if (!el) return;
    if (!didInitialSeekRef.current && resumeSecRef.current > 5 && el.duration > resumeSecRef.current) {
      el.currentTime = resumeSecRef.current;
      didInitialSeekRef.current = true;
    }
    syncAudioTracks();
    syncTextTracks();
    ensureMediaOnce().catch(() => {});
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
        initialPositionSec,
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

  return (
    <div
      className="fixed inset-0 z-50 bg-[#07080B] text-white flex flex-col"
      style={{ '--ezmv-sub-size': `${subSize}px` } as CSSProperties}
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
          {mediaType === 'tv' && (
            <button
              type="button"
              onClick={() => togglePanel('episodes')}
              className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-1.5 text-xs font-semibold cursor-pointer ${
                panel === 'episodes'
                  ? 'bg-[#E50914] border-[#E50914] text-white'
                  : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
              }`}
            >
              <ListVideo className="h-4 w-4" />
              <span className="hidden sm:inline">Episodes</span>
            </button>
          )}

          <button
            type="button"
            onClick={() => togglePanel('audio')}
            className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-1.5 text-xs font-semibold cursor-pointer ${
              panel === 'audio'
                ? 'bg-[#E50914] border-[#E50914] text-white'
                : 'bg-[#131418] border-[#252730] text-[#E0E0E6] hover:text-white'
            }`}
          >
            <Volume2 className="h-4 w-4" />
            <span className="hidden sm:inline">Audio</span>
          </button>

          <button
            type="button"
            onClick={() => togglePanel('subtitles')}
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
            onClick={() => togglePanel('sources')}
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
                    mediaRef={hlsAdapterRef}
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
                    onTimeUpdate={handleTimeUpdate}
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

        <PlayerDrawers
          panel={panel}
          renderedPanel={renderedPanel}
          onClose={() => setPanel('none')}
          ranked={ranked}
          activeStream={activeStream}
          copiedUrl={copiedUrl}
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
          audioTracks={audioTracks}
          onSelectAudioTrack={handleSelectAudioTrack}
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
  );
}
