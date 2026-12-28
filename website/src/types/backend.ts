export type MediaType = 'movie' | 'tv';
export type DashboardId = 'tamil' | 'english' | 'anime';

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
  list_entry_id?: number;
  trakt_type?: 'movie' | 'show' | 'season' | 'episode';
  season_number?: number;
  episode_number?: number;
  episode_title?: string;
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

export interface EmbedHealth {
  status: 'ok' | 'cf-gated' | 'degraded';
  latencyMs?: number;
  checkedAt?: string;
}

export interface EmbedProvider {
  id: string;
  provider: string;
  tier: 'core' | 'extras';
  bias?: 'global' | 'asian-friendly' | 'anime';
  tags?: string[];
  health?: EmbedHealth;
  description?: string;
  movieTemplate: string;
  tvTemplate: string;
}

export interface DomainsConfigResponse {
  embed_providers: EmbedProvider[];
  source_domains: Record<string, string>;
}
