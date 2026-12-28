import type { DashboardId, MovieSummary, StreamSource, TvSeasonSummary } from './backend';

export type LibraryMediaState = 'none' | 'watching' | 'caught_up' | 'completed';
export type StreamKind = 'hls' | 'native' | 'mkv' | 'embed' | 'external';

export interface StreamMetrics {
  ttfbMs: number;
  throughputMbPerSec: number;
  estimatedBitrateMbPerSec: number;
  headroomRatio: number;
  isQualified: boolean;
  bytesTransferred: number;
  explicitError?: string;
}

export interface EvaluatedStream extends StreamSource {
  kind: StreamKind;
  browserCompatible: boolean;
  incompatibilityReason?: string;
  embedProviderId?: string;
  embedTier?: 'core' | 'extras';
  embedBias?: 'global' | 'asian-friendly' | 'anime';
  embedTags?: string[];
  embedHealthStatus?: 'ok' | 'cf-gated' | 'degraded';
  embedRecommendReason?: string;
  embedDescription?: string;
  metrics?: StreamMetrics;
  isFailed?: boolean;
  failureReason?: string;
}

export type EmbedBatchId = 'recommended' | 'core' | 'extras';

export interface EmbedBatch {
  id: EmbedBatchId;
  label: string;
  subtitle: string;
  defaultOpen: boolean;
  streams: EvaluatedStream[];
}

export interface RankedStreamsResult {
  topStream: EvaluatedStream | null;
  playableStreams: EvaluatedStream[];
  fallbackStreams: EvaluatedStream[];
  externalOnlyStreams: EvaluatedStream[];
  failedStreams: EvaluatedStream[];
}

export interface PlaybackProgressInput {
  mediaKey: string;
  season?: number;
  episode?: number;
  positionMs: number;
  durationMs: number;
}

export interface MediaLibraryItem {
  mediaKey: string;
  movie: MovieSummary;
  seriesStatus?: string | null;
  isOngoing: boolean;
  seasons: TvSeasonSummary[];
  releasedEpisodes: Record<number, number[]>;
  libraryState: LibraryMediaState;
  activeSeason: number | null;
  activeEpisode: number | null;
  activePositionMs: number;
  activeDurationMs: number;
  lastWatchedSeason: number | null;
  lastWatchedEpisode: number | null;
  lastEmbedProviderId?: string | null;
  updatedAt: number;
}

export interface EpisodeProgressRecord {
  key: string;
  mediaKey: string;
  season: number;
  episode: number;
  positionMs: number;
  durationMs: number;
  isCompleted: boolean;
  updatedAt: number;
}

export interface WatchlistEntry {
  mediaKey: string;
  movie: MovieSummary;
  addedAt: number;
}

export type ExternalPlayerId = 'auto' | 'm3u' | 'vlc' | 'mpv-handler' | 'iina' | 'potplayer';

export interface AppSettings {
  apiBaseUrl: string;
  activeDashboard: DashboardId;
  preferredQuality: 'Auto' | '4K UHD' | '1080p' | '720p';
  preferredExternalPlayer: ExternalPlayerId;
  preferredAudioLangs: string[];
  preferredSubtitleLang: string;
  subtitleFontSize: number;
  subtitleDelaySeconds: number;
  hornetEnabled?: boolean;
  blockEmbedPopups?: boolean;
}

export interface OpenSubtitlesV3Entry {
  id?: string;
  url?: string;
  lang?: string;
  SubFileName?: string;
  downloads?: number;
}

export interface OpenSubtitlesV3Response {
  subtitles?: OpenSubtitlesV3Entry[];
}
