import type {
  ActorSummary,
  AdditionalMovieDetails,
  DashboardId,
  DashboardResponse,
  DomainsConfigResponse,
  Genre,
  LaneFilters,
  MediaType,
  MovieSummary,
  OpenSubtitlesV3Response,
  PaginatedLaneResponse,
  PaginatedResponse,
  PersonDetailsResponse,
  SearchFilters,
  StreamProgressPayload,
  StreamsResponse,
  SubtitleTrack,
  TvSeasonResponse,
} from '../types';
import { loadSettings, normalizeBaseUrl } from './settings';
import { normalizeAndDedupeSubtitles } from './subtitles';

let domainConfigPromise: Promise<DomainsConfigResponse> | null = null;

function baseUrl(): string {
  return loadSettings().apiBaseUrl;
}

async function getJson<T>(path: string, params?: Record<string, string | number | undefined>): Promise<T> {
  const url = new URL(`${baseUrl()}${path}`);
  if (params) {
    for (const [k, v] of Object.entries(params)) {
      if (v !== undefined && v !== '') url.searchParams.set(k, String(v));
    }
  }
  const res = await fetch(url.toString());
  if (!res.ok) throw new Error(`API ${res.status}: ${path}`);
  return res.json() as Promise<T>;
}

export const apiClient = {
  async testConnection(customUrl?: string): Promise<{ ok: boolean; message: string }> {
    const target = normalizeBaseUrl(customUrl) || baseUrl();
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 5000);
      const res = await fetch(`${target}/`, { signal: controller.signal });
      clearTimeout(timer);
      if (!res.ok) return { ok: false, message: `Server responded with HTTP ${res.status}` };
      return { ok: true, message: 'Connected successfully' };
    } catch (err) {
      return { ok: false, message: err instanceof Error ? err.message : 'Connection failed' };
    }
  },

  getDashboard(id: DashboardId, refresh = false): Promise<DashboardResponse> {
    return getJson<DashboardResponse>(`/api/v1/dashboard/${id}`, refresh ? { refresh: 'true' } : undefined);
  },

  getLaneItems(
    dashboardId: DashboardId,
    laneId: string,
    page = 1,
    filters: LaneFilters = {},
  ): Promise<PaginatedLaneResponse> {
    return getJson<PaginatedLaneResponse>(`/api/v1/dashboard/${dashboardId}/lanes/${laneId}`, {
      page,
      type: filters.media_type && filters.media_type !== 'all' ? filters.media_type : undefined,
      genre: filters.genre,
      year: filters.year,
      min_rating: filters.min_rating,
      sort_by: filters.sort_by,
    });
  },

  getMovieDetails(mediaType: MediaType, tmdbId: number): Promise<AdditionalMovieDetails> {
    return getJson<AdditionalMovieDetails>(`/api/v1/movies/${mediaType}/${tmdbId}`);
  },

  getTvSeason(tmdbId: number, seasonNumber: number): Promise<TvSeasonResponse> {
    return getJson<TvSeasonResponse>(`/api/v1/movies/tv/${tmdbId}/season/${seasonNumber}`);
  },

  async resolveMovies(
    imdbIds: string[],
    options?: { mediaType?: 'all' | MediaType; minRating?: number },
  ): Promise<MovieSummary[]> {
    if (!imdbIds.length) return [];
    const res = await fetch(`${baseUrl()}/api/v1/movies/resolve`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        imdb_ids: imdbIds.slice(0, 100),
        media_type: options?.mediaType && options.mediaType !== 'all' ? options.mediaType : undefined,
        min_rating: options?.minRating,
      }),
    });
    if (!res.ok) throw new Error(`Resolve failed (${res.status})`);
    const data = (await res.json()) as { items?: MovieSummary[] };
    return data.items || [];
  },

  searchCatalog(query: string, page = 1, filters: SearchFilters = {}): Promise<PaginatedResponse<MovieSummary>> {
    return getJson<PaginatedResponse<MovieSummary>>('/api/v1/search', {
      q: query.trim() || undefined,
      page,
      type: filters.media_type && filters.media_type !== 'all' ? filters.media_type : undefined,
      genre: filters.genre,
      year: filters.year,
      min_rating: filters.min_rating,
    });
  },

  getGenres(): Promise<Genre[]> {
    return getJson<Genre[]>('/api/v1/genres');
  },

  getCuratedActors(): Promise<ActorSummary[]> {
    return getJson<ActorSummary[]>('/api/v1/actors');
  },

  getPersonDetails(tmdbId: number): Promise<PersonDetailsResponse> {
    return getJson<PersonDetailsResponse>(`/api/v1/actors/${tmdbId}`);
  },

  async getSubtitles(
    mediaType: MediaType,
    imdbId: string,
    opts?: { season?: number; episode?: number; lang?: string },
  ): Promise<SubtitleTrack[]> {
    if (!imdbId.startsWith('tt')) return [];
    let tracks: SubtitleTrack[] = [];
    try {
      tracks = await getJson<SubtitleTrack[]>(`/api/v1/subtitles/${mediaType}/${imdbId}`, {
        season: opts?.season,
        episode: opts?.episode,
        lang: opts?.lang,
      });
    } catch {
      tracks = [];
    }

    if (!tracks.length) {
      const stremType = mediaType === 'tv' ? 'series' : 'movie';
      const stremId = mediaType === 'tv' && opts?.season && opts?.episode
        ? `${imdbId}:${opts.season}:${opts.episode}`
        : imdbId;
      try {
        const res = await fetch(`https://opensubtitles-v3.strem.io/subtitles/${stremType}/${stremId}.json`);
        if (res.ok) {
          const data = (await res.json()) as OpenSubtitlesV3Response;
          tracks = (data.subtitles || [])
            .filter((s) => Boolean(s.url))
            .map((s, idx) => ({
              name: s.SubFileName || s.lang || `Subtitle ${idx + 1}`,
              language: s.lang || 'Unknown',
              url: s.url!,
              popularity: s.downloads || 0,
            }));
        }
      } catch {
      }
    }

    return normalizeAndDedupeSubtitles(tracks);
  },

  async getDomainConfig(refresh = false): Promise<DomainsConfigResponse> {
    if (refresh || !domainConfigPromise) {
      domainConfigPromise = getJson<DomainsConfigResponse>('/api/v1/config/domains', refresh ? { refresh: 'true' } : undefined).catch((err) => {
        domainConfigPromise = null;
        throw err;
      });
    }
    return domainConfigPromise;
  },

  async fetchStreamsSSE(
    params: {
      imdbId: string;
      mediaType: MediaType;
      season?: number;
      episode?: number;
      originalLanguage?: string;
      defaultLanguage?: string;
      refresh?: boolean;
    },
    handlers: {
      onProgress?: (payload: StreamProgressPayload) => void;
      signal?: AbortSignal;
    } = {},
  ): Promise<StreamsResponse> {
    const url = new URL(`${baseUrl()}/api/v1/streams/${params.mediaType}/${params.imdbId}`);
    url.searchParams.set('sse', 'true');
    if (params.mediaType === 'tv' && params.season && params.episode) {
      url.searchParams.set('season', String(params.season));
      url.searchParams.set('episode', String(params.episode));
    }
    if (params.originalLanguage) url.searchParams.set('original_language', params.originalLanguage);
    if (params.defaultLanguage) url.searchParams.set('default_language', params.defaultLanguage);
    if (params.refresh) url.searchParams.set('refresh', 'true');

    const res = await fetch(url.toString(), {
      headers: { Accept: 'text/event-stream' },
      signal: handlers.signal,
    });
    if (!res.ok) throw new Error(`Stream lookup failed (${res.status})`);

    const contentType = res.headers.get('content-type') || '';
    if (contentType.includes('application/json') || !res.body) {
      return res.json() as Promise<StreamsResponse>;
    }

    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let buffer = '';
    let finalResult: StreamsResponse | null = null;

    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true });
      const blocks = buffer.split('\n\n');
      buffer = blocks.pop() || '';

      for (const block of blocks) {
        let eventName = 'message';
        const dataLines: string[] = [];
        for (const rawLine of block.split('\n')) {
          const line = rawLine.trimEnd();
          if (line.startsWith('event:')) eventName = line.slice(6).trim();
          else if (line.startsWith('data:')) dataLines.push(line.slice(5).trim());
        }
        if (!dataLines.length) continue;
        const rawData = dataLines.join('\n');
        try {
          const parsed = JSON.parse(rawData);
          if (eventName === 'progress') handlers.onProgress?.(parsed as StreamProgressPayload);
          else if (eventName === 'done') finalResult = parsed as StreamsResponse;
          else if (eventName === 'error') throw new Error(parsed?.error || 'Stream resolution error');
        } catch (err) {
          if (eventName === 'error') throw err;
        }
      }
    }

    if (!finalResult) throw new Error('Stream search ended without results');
    return finalResult;
  },
};
