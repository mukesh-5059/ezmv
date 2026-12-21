export type Bindings = {
  DB: D1Database;
  CONFIG_KV: KVNamespace;
  MDBLIST_API_KEY?: string;
  TMDB_API_KEY?: string;
  TMDB_READ_ACCESS_TOKEN?: string;
  PENGUPLAY_MANIFEST_URL?: string;
  HDHUB_MANIFEST_URL?: string;
  PLAVIOHD_MANIFEST_URL?: string;
  NOTORRENT_MANIFEST_URL?: string;
};

export interface RequestTrace {
  steps: string[];
  add: (step: string) => void;
}

export type Variables = {
  trace: RequestTrace;
};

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
  media_type: 'movie' | 'tv';
  genres: Genre[];
  original_language: string;
  runtime: number;
}

export interface TvEpisodeSummary {
  episode_number: number;
  name: string;
  overview: string;
  still_path: string | null;
  air_date: string | null;
  runtime: number | null;
  is_released: boolean;
  search_title?: string;
  tvdb_season?: number;
  tvdb_episode?: number;
  absolute_episode?: number;
}

export interface TvSeasonSummary {
  season_number: number;
  name: string;
  episode_count: number;
  search_title?: string;
  anilist_id?: number;
  mal_id?: number | null;
  kitsu_id?: number | null;
  is_continuous?: boolean;
}

export interface TvSeasonResponse extends TvSeasonSummary{
  episodes: TvEpisodeSummary[];
}

export interface AdditionalMovieDetails {
  cast?: CastMember[];
  seasons?: TvSeasonSummary[];
  status?: string | null;
  is_ongoing?: boolean;
}

export interface LaneFilters {
  media_type?: 'all' | 'movie' | 'tv';
  genre?: string;
  year?: number;
  min_rating?: number;
  sort_by?: 'popular' | 'top_rated' | 'newest' | 'oldest' | 'title';
}

export interface SearchFilters {
  media_type?: 'all' | 'movie' | 'tv';
  year?: number;
  min_rating?: number;
  genre?: string;
}

export interface ListFilters {
  media_type?: 'all' | 'movie' | 'tv';
  sort_by?: 'rank' | 'added' | 'title' | 'released' | 'popularity' | 'votes';
  sort_order?: 'asc' | 'desc';
  genre?: string;
  year?: number;
  min_rating?: number;
}

export interface TraktListSummary {
  id: number;
  name: string;
  item_count: number;
  likes: number;
}

export interface PaginatedResponse<T> {
  items: T[];
  page: number;
  total_pages: number;
  total_items: number;
  has_more: boolean;
  next_page: number | null;
}

export type PaginatedMoviesResponse = PaginatedResponse<MovieSummary>;
export type PaginatedListsResponse = PaginatedResponse<TraktListSummary>;

export interface PaginatedLaneResponse extends PaginatedMoviesResponse {
  id: string;
  title: string;
}

export interface DashboardResponse {
  id: string;
  title: string;
  billboard?: MovieSummary[];
  lanes: PaginatedLaneResponse[];
}

export interface SubtitleTrack {
  name: string;
  language: string;
  url: string;
  popularity: number;
}

export interface DashboardSummary {
  id: string;
  title: string;
}

export interface LaneConfig {
  id: string;
  title: string;
}

export interface DashboardConfig {
  id: string;
  title: string;
  lanes: LaneConfig[];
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

export type StreamProgressStatus = 'searching' | 'resolved' | 'error';

export interface StreamProgressPayload {
  provider: string;
  status: StreamProgressStatus;
  count?: number;
}

export interface StreamsResponse {
  imdb_id: string;
  media_type: 'movie' | 'tv';
  season?: number;
  episode?: number;
  streams: StreamSource[];
}
