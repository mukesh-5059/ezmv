export type MediaType = 'movie' | 'tv';
export type DashboardId = 'tamil' | 'english' | 'anime';
export type LibraryMediaState = 'none' | 'watching' | 'caught_up' | 'completed';

export interface Genre {
  slug: string;
  name: string;
}

export interface CastMember {
  tmdb_id: number;
  name: string;
  character: string;
  profile_path?: string | null;
  order?: number;
}

export interface MovieSummary {
  imdb_id: string;
  tmdb_id: number | null;
  title: string;
  overview: string;
  release_date: string;
  poster_path: string;
  backdrop_path: string;
  rating_score: number;
  vote_count: number;
  media_type: MediaType;
  genres: Genre[];
  original_language: string;
  runtime: number;
}

export interface TvSeasonSummary {
  season_number: number;
  name: string;
  episode_count: number;
}

export interface TvEpisodeSummary {
  episode_number: number;
  name: string;
  overview: string;
  still_path: string | null;
  air_date: string | null;
  runtime: number | null;
  is_released: boolean;
}

export interface TvSeasonResponse extends TvSeasonSummary {
  episodes: TvEpisodeSummary[];
}

export interface AdditionalMovieDetails {
  cast?: CastMember[];
  seasons?: TvSeasonSummary[];
  status?: string | null;
  is_ongoing?: boolean;
}

export interface PaginatedResponse<T> {
  items: T[];
  page: number;
  total_pages: number;
  total_items: number;
  has_more: boolean;
  next_page: number | null;
}

export interface PaginatedLaneResponse extends PaginatedResponse<MovieSummary> {
  id: string;
  title: string;
}

export interface DashboardResponse {
  id: DashboardId;
  title: string;
  billboard?: MovieSummary[];
  lanes: PaginatedLaneResponse[];
}

export interface LaneFilters {
  media_type?: 'all' | MediaType;
  genre?: string;
  year?: number;
  min_rating?: number;
  sort_by?: 'popular' | 'top_rated' | 'newest' | 'oldest' | 'title';
}

export interface SearchFilters {
  media_type?: 'all' | MediaType;
  genre?: string;
  year?: number;
  min_rating?: number;
}

export interface ListFilters {
  media_type?: 'all' | MediaType;
  genre?: string;
  year?: number;
  min_rating?: number;
  sort_by?: 'rank' | 'added' | 'title' | 'released' | 'popularity' | 'votes';
  sort_order?: 'asc' | 'desc';
}

export interface TraktListSummary {
  id: number;
  name: string;
  description: string;
  user_name: string;
  slug: string;
  item_count: number;
  likes: number;
  sort_by?: string;
  sort_how?: string;
}

export interface ActorSummary {
  tmdb_id: number;
  name: string;
  biography: string;
  profile_path: string | null;
}

export interface PersonDetailsResponse extends ActorSummary {
  popular: MovieSummary[];
  recent: MovieSummary[];
}

export interface SubtitleTrack {
  name: string;
  language: string;
  url: string;
  popularity: number;
}

export interface StreamSource {
  url: string;
  quality: string;
  filename?: string;
  size_bytes?: number;
  formatted_size?: string;
  priority?: number;
  provider: string;
  host?: string;
  languages?: string[];
  headers?: Record<string, string>;
}

export type StreamKind = 'hls' | 'native' | 'mkv' | 'external';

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
  metrics?: StreamMetrics;
  isFailed?: boolean;
  failureReason?: string;
}

export interface RankedStreamsResult {
  topStream: EvaluatedStream | null;
  playableStreams: EvaluatedStream[];
  fallbackStreams: EvaluatedStream[];
  externalOnlyStreams: EvaluatedStream[];
  failedStreams: EvaluatedStream[];
}

export interface StreamProgressPayload {
  provider: string;
  status: 'searching' | 'resolved' | 'error';
  count?: number;
}

export interface StreamsResponse {
  imdb_id: string;
  media_type: MediaType;
  season?: number;
  episode?: number;
  streams: StreamSource[];
}

export interface ContinueWatchingEntry {
  mediaKey: string;
  imdbId: string;
  tmdbId: number | null;
  title: string;
  posterPath: string;
  backdropPath: string;
  mediaType: MediaType;
  season?: number;
  episode?: number;
  positionMs: number;
  durationMs: number;
  updatedAt: number;
  overview?: string;
  releaseDate?: string;
  ratingScore?: number;
  voteCount?: number;
  genres?: string[];
  originalLanguage?: string;
  seasons?: TvSeasonSummary[];
  seriesStatus?: string | null;
  isOngoing?: boolean;
}

export interface MediaLibraryItem {
  mediaKey: string;
  imdbId: string;
  tmdbId: number | null;
  mediaType: MediaType;
  title: string;
  posterPath: string;
  backdropPath: string;
  overview: string;
  releaseDate: string;
  ratingScore: number;
  voteCount: number;
  genres: string[];
  originalLanguage: string;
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
  imdbId: string;
  tmdbId: number | null;
  mediaType: MediaType;
  title: string;
  posterPath: string;
  backdropPath: string;
  overview: string;
  releaseDate: string;
  ratingScore: number;
  voteCount: number;
  genres: string[];
  originalLanguage: string;
  addedAt: number;
}

export interface AppSettings {
  apiBaseUrl: string;
  activeDashboard: DashboardId;
  preferredQuality: 'Auto' | '4K UHD' | '1080p' | '720p';
  preferredAudioLangs: string[];
  preferredSubtitleLang: string;
  subtitleFontSize: 'small' | 'medium' | 'large';
  subtitleDelaySeconds: number;
}
