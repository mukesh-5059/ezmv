import type { MediaType } from './backend';

export type TraktMediaType = 'movie' | 'show' | 'season' | 'episode' | 'person';

export interface TraktIds {
  trakt?: number;
  slug?: string;
  imdb?: string;
  tmdb?: number;
  tvdb?: number;
}

export interface TraktMoviePayload {
  title?: string;
  year?: number;
  ids?: TraktIds;
}

export interface TraktShowPayload {
  title?: string;
  year?: number;
  ids?: TraktIds;
}

export interface TraktSeasonPayload {
  number: number;
  ids?: TraktIds;
}

export interface TraktEpisodePayload {
  season: number;
  number: number;
  title?: string;
  ids?: TraktIds;
}

export interface TraktPersonSocialIds {
  twitter?: string | null;
  instagram?: string | null;
  facebook?: string | null;
  youtube?: string | null;
  tiktok?: string | null;
  wikipedia?: string | null;
  wikipedia_language?: string | null;
}

export interface TraktPersonImages {
  headshot?: string[];
  fanart?: string[];
}

export interface TraktPersonPayload {
  name?: string;
  ids?: TraktIds;
  biography?: string | null;
  summary?: string | null;
  birthday?: string | null;
  death?: string | null;
  birthplace?: string | null;
  homepage?: string | null;
  gender?: string | null;
  known_for_department?: string | null;
  social_ids?: TraktPersonSocialIds | null;
  images?: TraktPersonImages | null;
}

export interface TraktPersonSearchItem {
  score?: number;
  type?: string;
  person?: TraktPersonPayload;
}

export interface TraktPersonDetails {
  traktId: number;
  tmdbId: number;
  imdbId?: string;
  slug: string;
  name: string;
  biography: string;
  summary: string;
  birthday: string | null;
  death: string | null;
  birthplace: string | null;
  knownForDepartment: string | null;
  headshot: string | null;
  fanart: string | null;
  homepage: string | null;
  socialIds: TraktPersonSocialIds | null;
}

export interface TraktListEntry {
  rank?: number;
  id?: number;
  listed_at?: string;
  notes?: string | null;
  type?: TraktMediaType | string;
  movie?: TraktMoviePayload;
  show?: TraktShowPayload;
  season?: TraktSeasonPayload;
  episode?: TraktEpisodePayload;
  person?: TraktPersonPayload;
}

export interface TraktListRawObject {
  id?: number;
  name?: string;
  description?: string;
  username?: string;
  user_name?: string;
  slug?: string;
  item_count?: number;
  itemCount?: number;
  likes?: number;
  like_count?: number;
  sort_by?: string;
  sort_how?: string;
  ids?: TraktIds;
  user?: {
    username?: string;
  };
}

export interface TraktListItemResponse extends TraktListRawObject {
  list?: TraktListRawObject;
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

export interface ListFilters {
  media_type?: 'all' | MediaType;
  genre?: string;
  year?: number;
  min_rating?: number;
  sort_by?: 'rank' | 'added' | 'title' | 'released' | 'popularity' | 'votes';
  sort_order?: 'asc' | 'desc';
}
