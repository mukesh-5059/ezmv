import { useEffect, useState } from 'react';
import { Check, ChevronDown, ChevronRight, Copy, ExternalLink, Loader2, Minus, Play, Plus, RefreshCw, Search, ShieldCheck, X } from 'lucide-react';
import type {
  EmbedBatch,
  EpisodeProgressRecord,
  EvaluatedStream,
  ExternalPlayerId,
  RankedStreamsResult,
  StreamSource,
  SubtitleTrack,
  TvEpisodeSummary,
  TvSeasonResponse,
  TvSeasonSummary,
} from '../types';
import { MAX_SUBTITLE_FONT_SIZE, MIN_SUBTITLE_FONT_SIZE, saveSettings } from '../lib/settings';
import { formatBytes, getExternalPlayerAction } from '../lib/streamRanker';
import { useSheetDrag } from '../lib/useSheetDrag';
import { ExternalPlayerSelect } from './ExternalPlayerSelect';

export { ExternalPlayerSelect };

export type PlayerPanel = 'none' | 'sources' | 'subtitles' | 'episodes';

export interface EmbeddedSubtitleOption {
  id: string;
  label: string;
  language: string;
  active: boolean;
}

export interface SubtitleLanguageOption {
  language: string;
  count: number;
}

export function ExternalPlayerTrigger({
  stream,
  player,
  title,
  compact = false,
  className,
}: {
  stream: StreamSource;
  player: ExternalPlayerId;
  title?: string;
  compact?: boolean;
  className: string;
}) {
  const action = getExternalPlayerAction(stream, { player, title });
  const text = compact ? action.shortLabel : action.label;
  if (action.href) {
    return (
      <a href={action.href} className={className}>
        <ExternalLink className="h-3.5 w-3.5 shrink-0" />
        <span>{text}</span>
      </a>
    );
  }
  return (
    <button type="button" onClick={action.onLaunch} className={className}>
      <ExternalLink className="h-3.5 w-3.5 shrink-0" />
      <span>{text}</span>
    </button>
  );
}

function getUBlockInstallLink(): { label: string; href: string } {
  if (typeof navigator === 'undefined') {
    return { label: 'Install uBlock Origin Lite', href: 'https://chromewebstore.google.com/detail/ublock-origin-lite/ddkjiahejlhfcafbddmgiahcphecmpfh' };
  }
  const ua = navigator.userAgent;
  if (/Firefox\//i.test(ua)) return { label: 'Install uBlock Origin', href: 'https://addons.mozilla.org/addon/ublock-origin/' };
  if (/Edg\//i.test(ua)) return { label: 'Install uBlock Origin Lite', href: 'https://microsoftedge.microsoft.com/addons/detail/ublock-origin-lite/cimighlppcgcoapaliogpjjdehbnofhn' };
  if (/Safari\//i.test(ua) && !/Chrome|Chromium|CriOS/i.test(ua)) {
    return { label: 'Install uBlock Origin Lite', href: 'https://apps.apple.com/app/ublock-origin-lite/id6745342698' };
  }
  return { label: 'Install uBlock Origin Lite', href: 'https://chromewebstore.google.com/detail/ublock-origin-lite/ddkjiahejlhfcafbddmgiahcphecmpfh' };
}

export function EmbedAdBlockTip() {
  const { label, href } = getUBlockInstallLink();
  return (
    <div className="rounded-xl bg-[#1C1D24]/80 border border-[#252730] p-3 text-left flex items-start gap-2.5">
      <ShieldCheck className="h-4 w-4 text-emerald-400 shrink-0 mt-0.5" />
      <div className="min-w-0 flex-1 space-y-1.5">
        <div className="text-xs font-semibold text-white">Block ads &amp; popups in embedded players</div>
        <p className="text-[11px] text-[#9E9EA7] leading-relaxed">
          Embedded players run their own ads. Download uBlock Origin to block popups and overlays automatically.
        </p>
        <div className="flex flex-wrap items-center gap-3 pt-0.5">
          <a
            href={href}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-1 rounded-lg bg-[#252730] hover:bg-[#30323E] px-2.5 py-1.5 text-[11px] font-semibold text-white"
          >
            <span>{label}</span>
            <ExternalLink className="h-3 w-3" />
          </a>
          <a
            href="https://github.com/gorhill/uBlock#ublock-origin-ubo"
            target="_blank"
            rel="noopener noreferrer"
            className="text-[11px] font-medium text-[#9E9EA7] hover:text-white underline underline-offset-2"
          >
            All browsers
          </a>
        </div>
      </div>
    </div>
  );
}

interface PlayerDrawersProps {
  panel: PlayerPanel;
  renderedPanel: Exclude<PlayerPanel, 'none'>;
  onClose: () => void;
  ranked: RankedStreamsResult | null;
  loadingStreams?: boolean;
  statusMessage?: string;
  embedStreams?: EvaluatedStream[];
  embedBatches?: EmbedBatch[];
  activeStream: EvaluatedStream | null;
  copiedUrl: string | null;
  mediaTitle?: string;
  externalPlayer: ExternalPlayerId;
  onExternalPlayerChange: (next: ExternalPlayerId) => void;
  onSelectStream: (stream: EvaluatedStream) => void;
  onRefreshStreams: () => void;
  onCopyUrl: (url: string) => void;
  availableLanguages: SubtitleLanguageOption[];
  totalOpenSubtitlesCount: number;
  embeddedSubTracks: EmbeddedSubtitleOption[];
  visibleSubtitles: SubtitleTrack[];
  loadingSubtitles: boolean;
  selectedSub: SubtitleTrack | null;
  externalSubActive: boolean;
  subtitlesOff: boolean;
  subLangFilter: string;
  subSearchQuery: string;
  subDelay: number;
  subSize: number;
  onSubLangFilter: (lang: string) => void;
  onSubSearchQuery: (query: string) => void;
  onDisableSubtitles: () => void;
  onSelectEmbeddedSub: (id: string) => void;
  onSelectSub: (track: SubtitleTrack) => void;
  onSubDelayChange: (next: number) => void;
  onSubSizeChange: (next: number) => void;
  isTv: boolean;
  currentSeason?: number;
  currentEpisode?: number;
  seasons: TvSeasonSummary[];
  drawerSeasonNum: number;
  drawerSeason: TvSeasonResponse | null;
  loadingSeason: boolean;
  episodeProgress: Record<string, EpisodeProgressRecord>;
  onSelectDrawerSeason: (seasonNum: number) => void;
  onSelectEpisode: (seasonNum: number, ep: TvEpisodeSummary) => void;
}

const PANEL_TITLES: Record<Exclude<PlayerPanel, 'none'>, string> = {
  sources: 'Switch Stream',
  subtitles: 'Subtitles & Timing',
  episodes: 'Episodes',
};

export function PlayerDrawers(props: PlayerDrawersProps) {
  const {
    panel,
    renderedPanel,
    onClose,
    ranked,
    loadingStreams = false,
    statusMessage,
    embedStreams = [],
    embedBatches,
    activeStream,
    copiedUrl,
    mediaTitle,
    externalPlayer = 'auto',
    onExternalPlayerChange,
    onSelectStream,
    onRefreshStreams,
    onCopyUrl,
    availableLanguages = [],
    totalOpenSubtitlesCount = 0,
    embeddedSubTracks = [],
    visibleSubtitles = [],
    loadingSubtitles = false,
    selectedSub,
    externalSubActive = false,
    subtitlesOff = true,
    subLangFilter = 'All',
    subSearchQuery = '',
    subDelay = 0,
    subSize = 22,
    onSubLangFilter,
    onSubSearchQuery,
    onDisableSubtitles,
    onSelectEmbeddedSub,
    onSelectSub,
    onSubDelayChange,
    onSubSizeChange,
    isTv,
    currentSeason,
    currentEpisode,
    seasons,
    drawerSeasonNum,
    drawerSeason,
    loadingSeason,
    episodeProgress,
    onSelectDrawerSeason,
    onSelectEpisode,
  } = props;

  const resolvedEmbedBatches: EmbedBatch[] =
    embedBatches?.length
      ? embedBatches
      : embedStreams.length
        ? [{ id: 'core', label: 'Web Embeds', subtitle: 'Browser embed players', defaultOpen: true, streams: embedStreams }]
        : [];
  const totalEmbedCount = resolvedEmbedBatches.reduce((sum, b) => sum + b.streams.length, 0);
  const [openEmbedBatches, setOpenEmbedBatches] = useState<Record<string, boolean>>({});
  const toggleEmbedBatch = (id: string, currentOpen: boolean) =>
    setOpenEmbedBatches((prev) => ({ ...prev, [id]: !currentOpen }));

  const isOpen = panel !== 'none';
  const [bodyMounted, setBodyMounted] = useState(isOpen);
  const { expanded, sheetRef, handleProps } = useSheetDrag({
    isOpen,
    onClose,
    expandable: true,
    mobileOnlyBelowSm: true,
  });

  useEffect(() => {
    if (isOpen) {
      setBodyMounted(true);
      return;
    }
    const timer = window.setTimeout(() => setBodyMounted(false), 300);
    return () => window.clearTimeout(timer);
  }, [isOpen]);

  const sheetHeightClass = expanded
    ? 'h-[92dvh] max-h-none'
    : 'h-[68dvh] [@media(max-height:500px)]:h-[88dvh] max-h-[640px]';

  return (
    <>
      <div
        onClick={onClose}
        aria-hidden={!isOpen}
        className={`absolute inset-0 z-30 bg-black/55 transition-opacity duration-200 ${
          isOpen ? 'opacity-100 pointer-events-auto' : 'opacity-0 pointer-events-none'
        }`}
      />

      <aside
        ref={sheetRef}
        aria-hidden={!isOpen}
        className={`absolute inset-x-0 bottom-0 ${sheetHeightClass} rounded-t-2xl border-t sm:inset-x-auto sm:top-0 sm:right-0 sm:bottom-0 sm:h-auto sm:[@media(max-height:500px)]:h-auto sm:max-h-none sm:w-[440px] sm:[@media(max-height:500px)]:w-[380px] lg:w-[480px] sm:rounded-none sm:border-t-0 sm:border-l z-40 bg-[#0E1015] border-[#1C1D24] flex flex-col transition-transform duration-300 ease-[cubic-bezier(0.22,1,0.36,1)] ${
          isOpen
            ? 'translate-y-0 sm:translate-x-0 pointer-events-auto'
            : 'translate-y-full sm:translate-y-0 sm:translate-x-full pointer-events-none'
        }`}
      >
        <div {...handleProps} className="touch-none sm:touch-auto select-none shrink-0">
          <div className="sm:hidden flex justify-center pt-2.5 pb-1">
            <div className="h-1 w-10 rounded-full bg-[#30323E]" />
          </div>
          <div className="h-12 sm:h-14 px-4 sm:px-5 border-b border-[#1C1D24] flex items-center justify-between">
            <h2 className="text-base font-bold text-white">{PANEL_TITLES[renderedPanel]}</h2>
            <button
              type="button"
              aria-label="Close panel"
              onClick={onClose}
              className="h-10 w-10 sm:h-9 sm:w-9 flex items-center justify-center rounded-lg text-[#9E9EA7] hover:bg-[#1C1D24] hover:text-white active:scale-[0.95] cursor-pointer"
            >
              <X className="h-5 w-5" />
            </button>
          </div>
        </div>

        {bodyMounted && renderedPanel === 'sources' && (
          <div className="flex-1 min-h-0 overflow-y-auto overscroll-y-contain touch-pan-y p-4 sm:p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] space-y-5 scrollbar-thin">
            <label className="block space-y-2">
              <span className="block text-sm font-semibold text-[#9E9EA7]">External Player</span>
              <ExternalPlayerSelect value={externalPlayer} onChange={onExternalPlayerChange} />
            </label>

            <div className="flex items-center justify-between">
              <span className="text-sm font-semibold text-[#9E9EA7]">
                Playable in Browser ({ranked?.playableStreams.length ?? 0})
              </span>
              <button
                type="button"
                onClick={onRefreshStreams}
                className="inline-flex min-h-[36px] sm:min-h-0 items-center gap-1.5 px-2 -mr-2 text-xs font-semibold text-[#E50914] cursor-pointer"
              >
                <RefreshCw className="h-3.5 w-3.5" />
                <span>Refresh</span>
              </button>
            </div>

            <div className="space-y-2.5">
              {loadingStreams && (
                <div className="rounded-xl bg-[#131418] border border-[#1C1D24] px-3.5 py-2.5 flex items-center gap-2.5 text-xs text-[#9E9EA7]">
                  <Loader2 className="h-3.5 w-3.5 animate-spin text-[#E50914] shrink-0" />
                  <span className="truncate">{statusMessage || 'Searching backend streams in background…'}</span>
                </div>
              )}
              {(ranked?.playableStreams || []).map((s) => {
                const isCurrent = activeStream?.url === s.url;
                const sizeLabel = s.formatted_size || formatBytes(s.size_bytes);
                return (
                  <div
                    key={s.url}
                    className={`rounded-xl border p-3.5 transition-colors ${
                      isCurrent
                        ? 'bg-[#E50914]/15 border-[#E50914]'
                        : 'bg-[#131418] border-[#1C1D24] hover:border-[#30323E]'
                    }`}
                  >
                    <button type="button" onClick={() => onSelectStream(s)} className="w-full text-left cursor-pointer">
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-sm font-bold text-white">
                          {s.quality} · {s.provider}
                        </span>
                        <span className="rounded bg-[#1C1D24] px-2 py-0.5 text-[11px] font-semibold uppercase text-[#E0E0E6]">
                          {s.kind}
                        </span>
                      </div>
                      <div className="mt-1.5 flex flex-wrap items-center gap-2.5 text-xs text-[#9E9EA7] tabular-nums">
                        {sizeLabel && <span>{sizeLabel}</span>}
                        {s.metrics?.headroomRatio ? <span>{s.metrics.headroomRatio.toFixed(1)}x speed</span> : null}
                        {s.languages?.length ? <span>{s.languages.join(', ')}</span> : null}
                      </div>
                    </button>
                    <div className="mt-2.5 pt-2.5 border-t border-[#1C1D24] flex flex-wrap items-center gap-4 text-xs">
                      <ExternalPlayerTrigger
                        stream={s}
                        player={externalPlayer}
                        title={mediaTitle}
                        compact
                        className="inline-flex min-h-[36px] sm:min-h-0 items-center gap-1.5 text-[#9E9EA7] hover:text-white cursor-pointer"
                      />
                      <button
                        type="button"
                        onClick={() => onCopyUrl(s.url)}
                        className="inline-flex min-h-[36px] sm:min-h-0 items-center gap-1.5 text-[#9E9EA7] hover:text-white cursor-pointer"
                      >
                        <Copy className="h-3.5 w-3.5" />
                        <span>{copiedUrl === s.url ? 'Copied' : 'Copy Link'}</span>
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>

            {(ranked?.externalOnlyStreams.length ?? 0) > 0 && (
              <div className="space-y-2.5 pt-2">
                <div className="text-sm font-semibold text-[#9E9EA7]">
                  External Player Only ({ranked?.externalOnlyStreams.length})
                </div>
                {ranked?.externalOnlyStreams.map((s) => (
                  <div
                    key={s.url}
                    className="rounded-xl bg-[#131418] border border-[#1C1D24] p-3.5 flex flex-col sm:flex-row sm:items-center justify-between gap-3"
                  >
                    <div className="min-w-0">
                      <div className="truncate text-sm font-bold text-white">
                        {s.quality} · {s.provider}
                      </div>
                      <div className="truncate text-xs text-[#6E717E] mt-0.5">{s.incompatibilityReason}</div>
                    </div>
                    <div className="flex items-center gap-2 shrink-0">
                      <ExternalPlayerTrigger
                        stream={s}
                        player={externalPlayer}
                        title={mediaTitle}
                        compact
                        className="inline-flex min-h-[40px] sm:min-h-0 flex-1 sm:flex-none justify-center items-center gap-1 rounded-lg bg-[#1C1D24] border border-[#30323E] px-3 py-1.5 text-xs font-semibold text-white cursor-pointer"
                      />
                      <button
                        type="button"
                        onClick={() => onCopyUrl(s.url)}
                        className="min-h-[40px] sm:min-h-0 rounded-lg bg-[#1C1D24] border border-[#30323E] px-3 py-1.5 text-xs font-semibold text-white cursor-pointer"
                      >
                        {copiedUrl === s.url ? 'Copied' : 'Copy'}
                      </button>
                    </div>
                  </div>
                ))}
              </div>
            )}

            {totalEmbedCount > 0 && (
              <div className="space-y-2.5 pt-2">
                <div className="text-sm font-semibold text-[#9E9EA7]">
                  Web Embeds ({totalEmbedCount})
                </div>
                <EmbedAdBlockTip />
                <div className="space-y-2.5">
                  {resolvedEmbedBatches.map((batch) => {
                    const hasActive = Boolean(activeStream && batch.streams.some((s) => s.url === activeStream.url));
                    const isOpen = openEmbedBatches[batch.id] ?? (batch.defaultOpen || hasActive);
                    return (
                      <div key={batch.id} className="rounded-xl border border-[#1C1D24] bg-[#0D0E12] overflow-hidden">
                        <button
                          type="button"
                          aria-expanded={isOpen}
                          onClick={() => toggleEmbedBatch(batch.id, isOpen)}
                          className="w-full px-3.5 py-2.5 flex items-center justify-between gap-2 text-left hover:bg-[#131418] transition-colors cursor-pointer"
                        >
                          <div className="min-w-0">
                            <div className="flex items-center gap-2">
                              {isOpen ? (
                                <ChevronDown className="h-4 w-4 text-[#9E9EA7] shrink-0" />
                              ) : (
                                <ChevronRight className="h-4 w-4 text-[#9E9EA7] shrink-0" />
                              )}
                              <span className="text-xs font-bold text-white uppercase tracking-wide">
                                {batch.label}
                              </span>
                              <span className="rounded bg-[#1C1D24] px-1.5 py-0.5 text-[11px] font-semibold text-[#9E9EA7] tabular-nums">
                                {batch.streams.length}
                              </span>
                            </div>
                            <div className="text-[11px] text-[#6E717E] pl-6 truncate">{batch.subtitle}</div>
                          </div>
                        </button>
                        {isOpen && (
                          <div className="p-2 pt-0 space-y-2">
                            {batch.streams.map((s) => {
                              const isCurrent = activeStream?.url === s.url;
                              const tierLabel = s.embedTier === 'extras' ? 'Extras' : 'Core';
                              const biasLabel = s.embedBias === 'asian-friendly' ? 'Asian-friendly' : s.embedBias === 'anime' ? 'Anime' : null;
                              const reasonLabel = s.embedRecommendReason || null;
                              const desc = s.failureReason || s.embedDescription || `${tierLabel} mirror · In-page embed player`;
                              return (
                                <button
                                  key={s.url}
                                  type="button"
                                  onClick={() => onSelectStream(s)}
                                  className={`w-full text-left rounded-xl border p-3 flex items-start justify-between gap-3 transition-colors cursor-pointer ${
                                    isCurrent
                                      ? 'bg-[#E50914]/15 border-[#E50914]'
                                      : s.isFailed
                                        ? 'bg-[#131418]/60 border-[#1C1D24] opacity-65 hover:opacity-100 hover:border-[#30323E]'
                                        : 'bg-[#131418] border-[#1C1D24] hover:border-[#30323E]'
                                  }`}
                                >
                                  <div className="min-w-0">
                                    <div className="flex flex-wrap items-center gap-1.5">
                                      <span className="text-sm font-bold text-white">{s.provider}</span>
                                      {reasonLabel && (
                                        <span
                                          className={`rounded px-1.5 py-0.5 text-[11px] font-medium ${
                                            s.isFailed
                                              ? 'bg-red-500/15 border border-red-500/30 text-red-300'
                                              : 'bg-[#E50914]/15 border border-[#E50914]/30 text-[#FF5A5F]'
                                          }`}
                                        >
                                          {reasonLabel}
                                        </span>
                                      )}
                                      {biasLabel && (
                                        <span className="rounded bg-[#1C1D24] px-1.5 py-0.5 text-[11px] font-medium text-[#E0E0E6]">
                                          {biasLabel}
                                        </span>
                                      )}
                                    </div>
                                    <div className="text-xs text-[#9E9EA7] mt-1 leading-relaxed">{desc}</div>
                                  </div>
                                  <span className="rounded bg-[#1C1D24] px-2 py-0.5 text-[11px] font-semibold uppercase text-[#E0E0E6] shrink-0">
                                    {tierLabel}
                                  </span>
                                </button>
                              );
                            })}
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
              </div>
            )}
          </div>
        )}

        {bodyMounted && renderedPanel === 'episodes' && isTv && (
          <div className="flex-1 min-h-0 overflow-y-auto overscroll-y-contain touch-pan-y p-4 sm:p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] space-y-4 scrollbar-thin">
            {seasons.length > 1 ? (
              <select
                aria-label="Season"
                value={drawerSeasonNum}
                onChange={(e) => onSelectDrawerSeason(Number(e.target.value))}
                className="w-full h-11 rounded-xl bg-[#131418] border border-[#252730] px-3.5 text-base sm:text-sm font-semibold text-white"
              >
                {seasons.map((s) => (
                  <option key={s.season_number} value={s.season_number}>
                    {s.season_number}. {s.name || `Season ${s.season_number}`} ({s.episode_count} eps)
                  </option>
                ))}
              </select>
            ) : (
              <div className="text-sm font-semibold text-[#9E9EA7]">
                {drawerSeason?.name || `Season ${drawerSeasonNum}`}
              </div>
            )}

            {loadingSeason ? (
              <div className="py-12 flex justify-center">
                <Loader2 className="h-6 w-6 animate-spin text-[#E50914]" />
              </div>
            ) : drawerSeason ? (
              <div className="space-y-2.5">
                {drawerSeason.episodes.map((ep) => {
                  const isPlayingThis = drawerSeasonNum === currentSeason && ep.episode_number === currentEpisode;
                  const prog = episodeProgress[`${drawerSeasonNum}:${ep.episode_number}`];
                  const watched = Boolean(prog?.isCompleted);
                  const ratio = !watched && prog && prog.durationMs > 0 ? prog.positionMs / prog.durationMs : 0;

                  return (
                    <button
                      key={ep.episode_number}
                      type="button"
                      disabled={!ep.is_released}
                      onClick={() => onSelectEpisode(drawerSeasonNum, ep)}
                      className={`w-full min-h-[64px] text-left rounded-xl border p-2.5 sm:p-3 flex items-center gap-3 sm:gap-3.5 transition-colors active:scale-[0.99] disabled:opacity-45 cursor-pointer ${
                        isPlayingThis
                          ? 'bg-[#E50914]/15 border-[#E50914]'
                          : 'bg-[#131418] border-[#1C1D24] hover:border-[#30323E]'
                      }`}
                    >
                      <div className="relative h-14 w-24 sm:h-16 sm:w-28 shrink-0 overflow-hidden rounded-lg bg-[#07080B]">
                        {ep.still_path ? (
                          <img src={ep.still_path} alt={ep.name} loading="lazy" decoding="async" className="h-full w-full object-cover" />
                        ) : (
                          <div className="h-full w-full flex items-center justify-center text-xs text-[#6E717E]">
                            E{ep.episode_number}
                          </div>
                        )}
                        {isPlayingThis && (
                          <div className="absolute inset-0 bg-black/45 flex items-center justify-center">
                            <Play className="h-4 w-4 text-white fill-white" />
                          </div>
                        )}
                        {ratio > 0 && (
                          <div className="absolute inset-x-0 bottom-0 h-1 bg-[#252730]">
                            <div className="h-full bg-[#E50914]" style={{ width: `${Math.round(ratio * 100)}%` }} />
                          </div>
                        )}
                      </div>

                      <div className="min-w-0 flex-1">
                        <div className="flex items-start sm:items-center gap-1.5">
                          <span className="text-xs font-bold text-[#9E9EA7] tabular-nums shrink-0 mt-0.5 sm:mt-0">
                            E{ep.episode_number}
                          </span>
                          <span className="line-clamp-2 sm:truncate text-[13px] sm:text-sm font-semibold text-white leading-snug">
                            {ep.name || `Episode ${ep.episode_number}`}
                          </span>
                        </div>
                        <div className="mt-1 flex items-center gap-2 text-xs text-[#9E9EA7] tabular-nums">
                          {ep.runtime ? <span>{ep.runtime}m</span> : null}
                          {isPlayingThis && <span className="text-[#E50914] font-semibold">Playing</span>}
                          {!ep.is_released && <span className="text-amber-400">Unreleased</span>}
                        </div>
                      </div>

                      {watched && <Check className="h-4 w-4 text-[#E50914] shrink-0" />}
                    </button>
                  );
                })}
              </div>
            ) : (
              <div className="py-8 text-center text-sm text-[#9E9EA7]">No episodes found for this season.</div>
            )}
          </div>
        )}

        {bodyMounted && renderedPanel === 'subtitles' && (
          <div className="flex-1 min-h-0 overflow-y-auto overscroll-y-contain touch-pan-y p-4 sm:p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] space-y-5 scrollbar-thin">
            <div className="rounded-xl bg-[#131418] border border-[#1C1D24] p-4 space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2.5">
                <span className="text-sm font-medium text-[#E0E0E6]">Timing Offset</span>
                <div className="flex items-center gap-2 tabular-nums">
                  {subDelay !== 0 && (
                    <button
                      type="button"
                      onClick={() => {
                        onSubDelayChange(0);
                        saveSettings({ subtitleDelaySeconds: 0 });
                      }}
                      className="h-10 sm:h-9 px-2.5 rounded-lg bg-[#1C1D24] text-xs font-medium text-[#9E9EA7] hover:text-white cursor-pointer"
                    >
                      Reset
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => {
                      const next = Number((subDelay - 0.5).toFixed(1));
                      onSubDelayChange(next);
                      saveSettings({ subtitleDelaySeconds: next });
                    }}
                    className="h-10 sm:h-9 px-3 rounded-lg bg-[#1C1D24] hover:bg-[#252730] text-sm font-semibold text-white cursor-pointer"
                  >
                    -0.5s
                  </button>
                  <span className="w-12 sm:w-14 text-center text-sm font-bold text-white">
                    {subDelay > 0 ? `+${subDelay}s` : `${subDelay}s`}
                  </span>
                  <button
                    type="button"
                    onClick={() => {
                      const next = Number((subDelay + 0.5).toFixed(1));
                      onSubDelayChange(next);
                      saveSettings({ subtitleDelaySeconds: next });
                    }}
                    className="h-10 sm:h-9 px-3 rounded-lg bg-[#1C1D24] hover:bg-[#252730] text-sm font-semibold text-white cursor-pointer"
                  >
                    +0.5s
                  </button>
                </div>
              </div>

              <div className="flex flex-wrap items-center justify-between gap-2.5">
                <span className="text-sm font-medium text-[#E0E0E6]">Subtitle Size</span>
                <div className="flex items-center gap-2 tabular-nums">
                  <button
                    type="button"
                    aria-label="Decrease subtitle size"
                    disabled={subSize <= MIN_SUBTITLE_FONT_SIZE}
                    onClick={() => {
                      const next = Math.max(MIN_SUBTITLE_FONT_SIZE, subSize - 2);
                      onSubSizeChange(next);
                      saveSettings({ subtitleFontSize: next });
                    }}
                    className="h-10 w-10 sm:h-9 sm:w-9 flex items-center justify-center rounded-lg bg-[#1C1D24] hover:bg-[#252730] text-white disabled:opacity-40 cursor-pointer"
                  >
                    <Minus className="h-4 w-4" />
                  </button>
                  <span className="w-14 text-center text-sm font-bold text-white">{subSize}px</span>
                  <button
                    type="button"
                    aria-label="Increase subtitle size"
                    disabled={subSize >= MAX_SUBTITLE_FONT_SIZE}
                    onClick={() => {
                      const next = Math.min(MAX_SUBTITLE_FONT_SIZE, subSize + 2);
                      onSubSizeChange(next);
                      saveSettings({ subtitleFontSize: next });
                    }}
                    className="h-10 w-10 sm:h-9 sm:w-9 flex items-center justify-center rounded-lg bg-[#1C1D24] hover:bg-[#252730] text-white disabled:opacity-40 cursor-pointer"
                  >
                    <Plus className="h-4 w-4" />
                  </button>
                </div>
              </div>
            </div>

            <div className="space-y-2.5">
              <select
                aria-label="Subtitle language"
                value={subLangFilter}
                onChange={(e) => onSubLangFilter(e.target.value)}
                className="w-full h-11 rounded-xl bg-[#131418] border border-[#252730] px-3.5 text-base sm:text-sm font-semibold text-white cursor-pointer"
              >
                <option value="All">All Languages ({totalOpenSubtitlesCount})</option>
                {availableLanguages.map(({ language, count }) => (
                  <option key={language} value={language}>
                    {language} ({count})
                  </option>
                ))}
              </select>

              <div className="relative">
                <Search className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 h-4 w-4 text-[#6E717E]" />
                <input
                  type="text"
                  value={subSearchQuery}
                  onChange={(e) => onSubSearchQuery(e.target.value)}
                  placeholder="Filter tracks by release or language…"
                  className="w-full h-11 sm:h-10 rounded-xl bg-[#131418] border border-[#252730] pl-10 pr-11 text-base sm:text-sm text-white placeholder:text-[#6E717E] focus:outline-none focus:border-[#E50914]"
                />
                {subSearchQuery && (
                  <button
                    type="button"
                    aria-label="Clear subtitle search"
                    onClick={() => onSubSearchQuery('')}
                    className="absolute right-1 top-1/2 -translate-y-1/2 flex h-10 w-10 sm:h-8 sm:w-8 items-center justify-center text-[#9E9EA7] hover:text-white cursor-pointer"
                  >
                    <X className="h-4 w-4" />
                  </button>
                )}
              </div>
            </div>

            <button
              type="button"
              onClick={onDisableSubtitles}
              className={`w-full min-h-[46px] rounded-xl border px-4 py-3 text-left text-sm font-semibold flex items-center justify-between cursor-pointer ${
                subtitlesOff
                  ? 'bg-[#E50914]/15 border-[#E50914] text-white'
                  : 'bg-[#131418] border-[#1C1D24] text-[#9E9EA7] hover:border-[#30323E] hover:text-white'
              }`}
            >
              <span>Off (No Subtitles)</span>
              {subtitlesOff && <Check className="h-4 w-4 text-[#E50914] shrink-0" />}
            </button>

            <div className="space-y-2">
              <div className="text-sm font-semibold text-[#9E9EA7]">
                Embedded Tracks ({embeddedSubTracks.length})
              </div>
              {embeddedSubTracks.length > 0 ? (
                embeddedSubTracks.map((track) => (
                  <button
                    key={track.id}
                    type="button"
                    onClick={() => onSelectEmbeddedSub(track.id)}
                    className={`w-full min-h-[46px] text-left rounded-xl border p-3.5 flex items-center justify-between gap-3 cursor-pointer ${
                      track.active
                        ? 'bg-[#E50914]/15 border-[#E50914] text-white'
                        : 'bg-[#131418] border-[#1C1D24] text-[#E0E0E6] hover:border-[#30323E]'
                    }`}
                  >
                    <div className="min-w-0">
                      <div className="truncate text-sm font-semibold">{track.label}</div>
                      {track.language && <div className="text-xs text-[#9E9EA7] mt-0.5">{track.language}</div>}
                    </div>
                    {track.active && <Check className="h-4 w-4 text-[#E50914] shrink-0" />}
                  </button>
                ))
              ) : (
                <div className="rounded-xl bg-[#131418] border border-[#1C1D24] px-4 py-3 text-xs text-[#6E717E]">
                  No embedded subtitle tracks in this stream.
                </div>
              )}
            </div>

            <div className="space-y-2">
              <div className="text-sm font-semibold text-[#9E9EA7]">
                OpenSubtitles ({visibleSubtitles.length})
              </div>
              {loadingSubtitles ? (
                <div className="py-8 flex items-center justify-center gap-2 text-sm text-[#9E9EA7]">
                  <Loader2 className="h-5 w-5 animate-spin text-[#E50914]" />
                  <span>Loading OpenSubtitles…</span>
                </div>
              ) : visibleSubtitles.length > 0 ? (
                visibleSubtitles.map((track) => {
                  const active = externalSubActive && selectedSub?.url === track.url;
                  return (
                    <button
                      key={track.url}
                      type="button"
                      onClick={() => onSelectSub(track)}
                      className={`w-full min-h-[48px] text-left rounded-xl border p-3.5 flex items-start justify-between gap-3 cursor-pointer ${
                        active
                          ? 'bg-[#E50914]/15 border-[#E50914] text-white'
                          : 'bg-[#131418] border-[#1C1D24] text-[#E0E0E6] hover:border-[#30323E]'
                      }`}
                    >
                      <div className="min-w-0 flex-1">
                        <div className="line-clamp-2 text-sm font-medium leading-snug">{track.name}</div>
                        <div className="text-xs text-[#9E9EA7] mt-1">{track.language}</div>
                      </div>
                      {active && <Check className="h-4 w-4 text-[#E50914] shrink-0 mt-0.5" />}
                    </button>
                  );
                })
              ) : (
                <div className="rounded-xl bg-[#131418] border border-[#1C1D24] px-4 py-3 text-xs text-[#6E717E]">
                  No OpenSubtitles tracks match this filter.
                </div>
              )}
            </div>
          </div>
        )}
      </aside>
    </>
  );
}
