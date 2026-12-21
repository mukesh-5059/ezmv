import { TvEpisodeSummary, TvSeasonResponse, TvSeasonSummary } from '../types/api';
import { CacheService } from './cache';

const SHIKIMORI_ENDPOINT = 'https://shikimori.io/api/graphql';
const ANIZIP_BASE = 'https://api.ani.zip/mappings';
const CINEMETA_BASE = 'https://v3-cinemeta.strem.io/meta/series';
const USER_AGENT = 'EzMV/1.0';
const CHAIN_CACHE_TTL = 86400;

interface ShikimoriStub {
  id: string;
  malId?: string | null;
  name?: string | null;
  english?: string | null;
  kind?: string | null;
  episodes?: number | null;
  episodesAired?: number | null;
  duration?: number | null;
  status?: string | null;
}

interface ShikimoriNode extends ShikimoriStub {
  related?: Array<{ relationEn?: string | null; anime?: ShikimoriStub | null }> | null;
}

interface AniZipEpisodeRaw {
  episode?: string | number;
  seasonNumber?: number;
  episodeNumber?: number;
  absoluteEpisodeNumber?: number;
  title?: Record<string, string | undefined>;
  overview?: string;
  summary?: string;
  airdate?: string;
  runtime?: number;
  length?: number;
  image?: string;
}

interface AniZipResponse {
  mappings?: {
    anilist_id?: number | null;
    mal_id?: number | null;
    kitsu_id?: number | null;
    thetvdb_id?: number | null;
    imdb_id?: string | null;
    themoviedb_id?: string | number | null;
  };
  episodes?: Record<string, AniZipEpisodeRaw>;
}

interface TmdbSeasonBrief {
  season_number: number;
  name?: string | null;
  episode_count?: number | null;
}

interface AnimeChainEntry {
  seasonNumber: number;
  seasonName?: string;
  startAbs?: number;
  endAbs?: number;
  anilistId: number | null;
  malId: number;
  kitsuId: number | null;
  title: string;
  episodeCount: number;
  status: string | null;
  episodesAired: number | null;
}

interface AnimeSeasonChain {
  missing?: boolean;
  mode: 'anime_entries' | 'tvdb_grouped';
  tmdbId: number;
  imdbId: string | null;
  rootMalId: number;
  rootAnilistId: number | null;
  rootTitle: string;
  seasons: TvSeasonSummary[];
  entries: AnimeChainEntry[];
}

function slimAniZipEpisodes(rawEps?: Record<string, AniZipEpisodeRaw>): Record<string, AniZipEpisodeRaw> {
  const out: Record<string, AniZipEpisodeRaw> = {};
  if (!rawEps) return out;
  for (const [k, v] of Object.entries(rawEps)) {
    if (!/^\d+$/.test(k) || Number(k) <= 0 || !v) continue;
    const t: Record<string, string | undefined> = {};
    if (v.title?.en) t.en = v.title.en;
    else if (v.title?.['x-jat']) t['x-jat'] = v.title['x-jat'];
    else if (v.title?.ja) t.ja = v.title.ja;
    out[k] = {
      ...(typeof v.seasonNumber === 'number' ? { seasonNumber: v.seasonNumber } : {}),
      ...(typeof v.episodeNumber === 'number' ? { episodeNumber: v.episodeNumber } : {}),
      ...(typeof v.absoluteEpisodeNumber === 'number' ? { absoluteEpisodeNumber: v.absoluteEpisodeNumber } : {}),
      ...(Object.keys(t).length ? { title: t } : {}),
      ...(v.overview || v.summary ? { overview: (v.overview || v.summary || '').replace(/\nSource:.*$/is, '').trim() } : {}),
      ...(v.airdate ? { airdate: v.airdate } : {}),
      ...(typeof (v.runtime ?? v.length) === 'number' ? { runtime: v.runtime ?? v.length } : {}),
      ...(v.image ? { image: v.image } : {}),
    };
  }
  return out;
}

const SHIKIMORI_QUERY = `
query($ids: String!) {
  animes(ids: $ids, limit: 1) {
    id
    malId
    name
    english
    kind
    episodes
    episodesAired
    duration
    status
    related {
      relationEn
      anime {
        id
        malId
        name
        english
        kind
        episodes
        episodesAired
        duration
        status
      }
    }
  }
}`;

export function isAnimeSeries(opts: {
  genres?: Array<string | { slug?: string; name?: string; id?: number }>;
  originalLanguage?: string | null;
  originCountries?: string[] | null;
}): boolean {
  const lang = (opts.originalLanguage || '').trim().toLowerCase();
  const countries = (opts.originCountries || []).map((c) => c.trim().toUpperCase());
  const rawGenres = opts.genres || [];

  let hasAnime = false;
  let hasAnimation = false;
  for (const g of rawGenres) {
    if (typeof g === 'string') {
      const low = g.trim().toLowerCase();
      if (low === 'anime') hasAnime = true;
      if (low === 'animation') hasAnimation = true;
    } else if (g) {
      const low = String(g.slug || g.name || '').trim().toLowerCase();
      if (low === 'anime') hasAnime = true;
      if (low === 'animation' || g.id === 16) hasAnimation = true;
    }
  }

  if (hasAnime) return true;
  if (hasAnimation && (lang === 'ja' || countries.includes('JP'))) return true;
  return false;
}

function pickTvPromotion(node: ShikimoriNode): ShikimoriStub | null {
  const selfKind = (node.kind || '').toLowerCase();
  if (selfKind === 'tv' || selfKind === 'tv_special' || selfKind === 'ona') return null;
  const rels = node.related || [];
  let best: ShikimoriStub | null = null;
  for (const rel of rels) {
    const r = (rel?.relationEn || '').trim();
    if (r !== 'Alternative Version' && r !== 'Full Story' && r !== 'Parent Story' && r !== 'Summary') continue;
    const candidate = rel.anime;
    if (!candidate) continue;
    if ((candidate.kind || '').toLowerCase() !== 'tv') continue;
    if (!best || (candidate.episodes ?? 0) > (best.episodes ?? 0)) best = candidate;
  }
  return best;
}

function pickTitle(node: ShikimoriStub): string {
  const eng = (node.english || '').trim();
  if (eng) return eng;
  return (node.name || '').trim() || 'Season';
}

function isTvSequelCandidate(node?: ShikimoriStub | null): node is ShikimoriStub {
  if (!node) return false;
  if (node.status === 'anons' && (!node.episodes || node.episodes <= 0)) return false;
  const kind = (node.kind || '').toLowerCase();
  if (kind === 'tv' || kind === 'tv_special' || kind === 'ona') return true;
  if (kind === 'special' && (node.duration ?? 0) >= 40) return true;
  return false;
}

function pickSequelEdge(node: ShikimoriNode): ShikimoriStub | null {
  const rels = node.related || [];
  let specialCandidate: ShikimoriStub | null = null;
  for (const rel of rels) {
    if (rel?.relationEn !== 'Sequel') continue;
    const candidate = rel.anime;
    if (!isTvSequelCandidate(candidate)) continue;
    const kind = (candidate.kind || '').toLowerCase();
    if (kind !== 'special' && kind !== 'tv_special') return candidate;
    specialCandidate ??= candidate;
  }
  return specialCandidate;
}

function pickPrequelEdge(node: ShikimoriNode): ShikimoriStub | null {
  const rels = node.related || [];
  const nodeKind = (node.kind || '').toLowerCase();
  for (const rel of rels) {
    if (rel?.relationEn !== 'Prequel') continue;
    const candidate = rel.anime;
    if (!candidate) continue;
    const kind = (candidate.kind || '').toLowerCase();
    if (nodeKind === 'tv' && kind !== 'tv') continue;
    if (kind === 'tv' || kind === 'ona') return candidate;
  }
  return null;
}

async function fetchJsonResult<T>(
  url: string,
  init?: RequestInit,
  timeoutMs = 10000,
): Promise<{ data: T | null; timedOut: boolean; status?: number; err?: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const resp = await fetch(url, {
      ...init,
      headers: {
        Accept: 'application/json',
        'User-Agent': USER_AGENT,
        ...(init?.headers || {}),
      },
      signal: controller.signal,
    });
    if (!resp.ok) {
      const errBody = await resp.text().catch(() => '');
      console.warn(`[AnimeFetch HTTP ${resp.status}] ${url} :: ${errBody.slice(0, 150)}`);
      return { data: null, timedOut: false, status: resp.status, err: errBody.slice(0, 60) };
    }
    return { data: (await resp.json()) as T, timedOut: false, status: resp.status };
  } catch (err: any) {
    const timedOut = err?.name === 'TimeoutError' || err?.name === 'AbortError';
    console.warn(`[AnimeFetch ERR${timedOut ? ' TIMEOUT' : ''}] ${url}: ${err?.message || err}`);
    return { data: null, timedOut, err: err?.message || String(err) };
  } finally {
    clearTimeout(timer);
  }
}

async function fetchJson<T>(url: string, init?: RequestInit, timeoutMs = 10000): Promise<T | null> {
  const res = await fetchJsonResult<T>(url, init, timeoutMs);
  return res.data;
}

async function fetchAniZip(query: string): Promise<{ data: AniZipResponse | null; timedOut: boolean; status?: number; err?: string }> {
  return fetchJsonResult<AniZipResponse>(`${ANIZIP_BASE}?${query}`, undefined, 15000);
}

async function fetchShikimoriNode(malId: number): Promise<{ node: ShikimoriNode | null; status?: number; err?: string }> {
  const res = await fetchJsonResult<{ data?: { animes?: ShikimoriNode[] | null } }>(
    SHIKIMORI_ENDPOINT,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': USER_AGENT,
      },
      body: JSON.stringify({ query: SHIKIMORI_QUERY, variables: { ids: String(malId) } }),
    },
    10000,
  );
  return { node: res.data?.data?.animes?.[0] ?? null, status: res.status, err: res.err };
}

function computeIsReleased(
  airDate: string | null,
  epNum: number,
  status: string | null,
  episodesAired: number | null,
  nowMs: number,
): boolean {
  if (airDate) {
    const ts = new Date(airDate).getTime();
    if (!Number.isNaN(ts)) return ts <= nowMs;
  }
  if (status === 'anons') return false;
  if (status === 'ongoing' && episodesAired != null && episodesAired > 0) return epNum <= episodesAired;
  return true;
}

function mapAniZipEpisode(
  epNum: number,
  raw: AniZipEpisodeRaw | undefined,
  opts: {
    searchTitle: string;
    fallbackSeason: number;
    status: string | null;
    episodesAired: number | null;
    isContinuous?: boolean;
    overrideAbsEp?: number;
    nowMs: number;
  },
): TvEpisodeSummary {
  const titleObj = raw?.title;
  const epTitle =
    (titleObj?.en || titleObj?.['x-jat'] || titleObj?.ja || '').trim() || `Episode ${epNum}`;
  const rawSummary = (raw?.overview || raw?.summary || '').replace(/\nSource:.*$/is, '').trim();
  const airDate = raw?.airdate?.trim() ? raw.airdate.trim() : null;
  const tvdbSeason = typeof raw?.seasonNumber === 'number' && raw.seasonNumber >= 0 ? raw.seasonNumber : opts.fallbackSeason;
  const tvdbEp = typeof raw?.episodeNumber === 'number' && raw.episodeNumber > 0 ? raw.episodeNumber : epNum;
  const rawAbs = typeof raw?.absoluteEpisodeNumber === 'number' && raw.absoluteEpisodeNumber > 0 ? raw.absoluteEpisodeNumber : undefined;
  const absEp = opts.overrideAbsEp ?? rawAbs;
  const checkEp = opts.isContinuous ? (absEp ?? epNum) : epNum;

  return {
    episode_number: epNum,
    name: epTitle,
    overview: rawSummary,
    still_path: raw?.image?.trim() ? raw.image.trim() : null,
    air_date: airDate,
    runtime: raw?.runtime ?? raw?.length ?? null,
    is_released: computeIsReleased(airDate, checkEp, opts.status, opts.episodesAired, opts.nowMs),
    search_title: opts.searchTitle,
    tvdb_season: tvdbSeason,
    tvdb_episode: tvdbEp,
    absolute_episode: absEp,
  };
}

export class AnimeService {
  private cache = new CacheService();
  private tmdbApiKey: string;

  constructor(tmdbApiKey = '') {
    this.tmdbApiKey = tmdbApiKey;
  }

  private rootEpsCacheKey(tmdbId: number): string {
    return `https://cache.internal/v1/anime-eps/tv/${tmdbId}`;
  }

  private async fetchTmdbSeasons(tmdbId: number): Promise<TmdbSeasonBrief[] | undefined> {
    if (!this.tmdbApiKey) return undefined;
    const cachedMeta = await this.cache.get<{ seasons?: TmdbSeasonBrief[] }>(
      `https://cache.internal/v1/tmdb-tv-meta/${tmdbId}`,
    );
    if (Array.isArray(cachedMeta?.seasons)) return cachedMeta.seasons;
    const data = await fetchJson<{ seasons?: TmdbSeasonBrief[] }>(
      `https://api.themoviedb.org/3/tv/${tmdbId}?api_key=${this.tmdbApiKey}`,
      undefined,
      6000,
    );
    return Array.isArray(data?.seasons) ? data.seasons : undefined;
  }

  async resolveChain(
    tmdbId: number,
    imdbId?: string | null,
    trace?: { add: (s: string) => void },
    tmdbSeasons?: TmdbSeasonBrief[],
    getTmdbSeasons?: () => Promise<TmdbSeasonBrief[] | undefined>,
  ): Promise<AnimeSeasonChain | null> {
    const cacheKey = `https://cache.internal/v6/anime-chain/tv/${tmdbId}`;
    const cached = await this.cache.get<AnimeSeasonChain>(cacheKey);
    if (cached) {
      if (cached.missing) {
        trace?.add('anime-chain:MISS-CACHED');
        return null;
      }
      trace?.add(`anime-chain:HIT(${cached.mode}:${cached.seasons.length})`);
      return cached;
    }

    const firstZip = await fetchAniZip(`themoviedb_id=${tmdbId}`);
    trace?.add(`zip1:${firstZip.status ?? (firstZip.timedOut ? 'TO' : firstZip.err ?? 'ERR')}(mal=${firstZip.data?.mappings?.mal_id ?? 'none'})`);
    let rootZip = firstZip.data;
    if (!rootZip?.mappings?.mal_id && !firstZip.timedOut && imdbId) {
      const secondZip = await fetchAniZip(`imdb_id=${encodeURIComponent(imdbId)}`);
      trace?.add(`zip2:${secondZip.status ?? 'ERR'}(mal=${secondZip.data?.mappings?.mal_id ?? 'none'})`);
      rootZip = secondZip.data;
    }
    let rootMalId = rootZip?.mappings?.mal_id;
    if (!rootMalId) {
      if (!firstZip.timedOut) {
        await this.cache.set(cacheKey, { missing: true, mode: 'anime_entries', tmdbId, imdbId: null, rootMalId: 0, rootAnilistId: null, rootTitle: '', seasons: [], entries: [] }, 3600);
      }
      return null;
    }

    const startRes = await fetchShikimoriNode(rootMalId);
    trace?.add(`shiki:${startRes.status ?? startRes.err ?? 'ERR'}(${startRes.node ? 'ok' : 'null'})`);
    let startNode = startRes.node;
    if (!startNode) return null;

    const promoted = pickTvPromotion(startNode);
    if (promoted) {
      const tvId = Number(promoted.malId || promoted.id);
      if (tvId && tvId !== rootMalId) {
        const [tvNodeRes, tvZipRes] = await Promise.all([
          fetchShikimoriNode(tvId),
          fetchAniZip(`mal_id=${tvId}`),
        ]);
        if (tvNodeRes.node) {
          startNode = tvNodeRes.node;
          rootMalId = tvId;
          if (tvZipRes.data) rootZip = tvZipRes.data;
          trace?.add(`promoted-tv:${tvId}`);
        }
      }
    }

    const backwardVisited = new Set<string>([String(startNode.id)]);
    for (let hop = 0; hop < 3; hop++) {
      const prev = pickPrequelEdge(startNode);
      const prevId = Number(prev?.malId || prev?.id);
      if (!prev || !prevId || backwardVisited.has(String(prevId))) break;
      backwardVisited.add(String(prevId));
      const fetchedPrev = (await fetchShikimoriNode(prevId)).node;
      if (!fetchedPrev) break;
      startNode = fetchedPrev;
    }

    const nodes: ShikimoriNode[] = [];
    const seen = new Set<string>();
    let current: ShikimoriNode | null = startNode;

    while (current && !seen.has(String(current.id)) && nodes.length < 25) {
      seen.add(String(current.id));
      nodes.push(current);

      const nextStub: ShikimoriStub | null = nodes.length < 25 ? pickSequelEdge(current) : null;
      const nextId: number = Number(nextStub?.malId || nextStub?.id);
      if (nextStub && nextId && !seen.has(String(nextId))) {
        current = (await fetchShikimoriNode(nextId)).node;
      } else {
        current = null;
      }
    }

    const rootTitle = pickTitle(startNode);
    const slimRootEps = slimAniZipEpisodes(rootZip?.episodes);
    const numericRootEps = Object.entries(slimRootEps)
      .map(([k, v]) => ({ num: Number(k), raw: v }));

    const tvdbSeasons = new Set<number>(
      numericRootEps
        .map((e) => e.raw.seasonNumber)
        .filter((s): s is number => typeof s === 'number' && s > 0),
    );

    const rootAnilistId = rootZip?.mappings?.anilist_id ?? null;
    let chain: AnimeSeasonChain;
    if (nodes.length === 1 && tvdbSeasons.size > 1) {
      const mId = Number(startNode.malId || startNode.id) || rootMalId;
      const seasons: TvSeasonSummary[] = [];
      const entries: AnimeChainEntry[] = [];

      const rawTmdb = tmdbSeasons ?? (getTmdbSeasons ? await getTmdbSeasons() : await this.fetchTmdbSeasons(tmdbId));
      const namedTmdb = (rawTmdb || [])
        .filter((s) => s.season_number > 0 && (s.episode_count || 0) > 0)
        .sort((a, b) => a.season_number - b.season_number);
      const hasCustomArcNames =
        namedTmdb.length > 1 &&
        namedTmdb.some((s) => s.name && !/^Season\s+\d+$/i.test(s.name.trim()));

      if (hasCustomArcNames) {
        let cursor = 1;
        for (const ts of namedTmdb) {
          const count = ts.episode_count || 0;
          const arcName = (ts.name || '').trim() || `Season ${ts.season_number}`;
          const startAbs = cursor;
          const endAbs = cursor + count - 1;
          cursor += count;

          seasons.push({
            season_number: ts.season_number,
            name: arcName,
            episode_count: count,
            search_title: rootTitle,
            anilist_id: rootAnilistId ?? undefined,
            mal_id: mId,
            kitsu_id: rootZip?.mappings?.kitsu_id ?? null,
            is_continuous: true,
          });
          entries.push({
            seasonNumber: ts.season_number,
            seasonName: arcName,
            startAbs,
            endAbs,
            anilistId: rootAnilistId,
            malId: mId,
            kitsuId: rootZip?.mappings?.kitsu_id ?? null,
            title: rootTitle,
            episodeCount: count,
            status: startNode.status ?? null,
            episodesAired: startNode.episodesAired ?? null,
          });
        }
      } else {
        const sortedSeasonNums = Array.from(tvdbSeasons).sort((a, b) => a - b);
        for (const sNum of sortedSeasonNums) {
          const count = numericRootEps.filter((e) => e.raw.seasonNumber === sNum).length;
          seasons.push({
            season_number: sNum,
            name: `Season ${sNum}`,
            episode_count: count,
            search_title: rootTitle,
            anilist_id: rootAnilistId ?? undefined,
            mal_id: mId,
            kitsu_id: rootZip?.mappings?.kitsu_id ?? null,
            is_continuous: true,
          });
          entries.push({
            seasonNumber: sNum,
            seasonName: `Season ${sNum}`,
            anilistId: rootAnilistId,
            malId: mId,
            kitsuId: rootZip?.mappings?.kitsu_id ?? null,
            title: rootTitle,
            episodeCount: count,
            status: startNode.status ?? null,
            episodesAired: startNode.episodesAired ?? null,
          });
        }
      }

      chain = {
        mode: 'tvdb_grouped',
        tmdbId,
        imdbId: imdbId || rootZip?.mappings?.imdb_id || null,
        rootMalId,
        rootAnilistId,
        rootTitle,
        seasons,
        entries,
      };
    } else {
      const seasons: TvSeasonSummary[] = [];
      const entries: AnimeChainEntry[] = [];

      nodes.forEach((n, idx) => {
        const sNum = idx + 1;
        const mId = Number(n.malId || n.id);
        const title = pickTitle(n);
        const isRoot = mId === rootMalId;
        const epCount =
          (n.episodes && n.episodes > 0 ? n.episodes : n.episodesAired) ??
          (isRoot ? numericRootEps.length : 0);

        seasons.push({
          season_number: sNum,
          name: title,
          episode_count: epCount || 0,
          search_title: title,
          anilist_id: isRoot ? rootAnilistId ?? undefined : undefined,
          mal_id: mId,
          kitsu_id: isRoot ? rootZip?.mappings?.kitsu_id ?? null : null,
        });
        entries.push({
          seasonNumber: sNum,
          anilistId: isRoot ? rootAnilistId : null,
          malId: mId,
          kitsuId: isRoot ? rootZip?.mappings?.kitsu_id ?? null : null,
          title,
          episodeCount: epCount || 0,
          status: n.status ?? null,
          episodesAired: n.episodesAired ?? null,
        });
      });

      chain = {
        mode: 'anime_entries',
        tmdbId,
        imdbId: imdbId || rootZip?.mappings?.imdb_id || null,
        rootMalId,
        rootAnilistId,
        rootTitle,
        seasons,
        entries,
      };
    }

    await Promise.all([
      this.cache.set(cacheKey, chain, CHAIN_CACHE_TTL),
      Object.keys(slimRootEps).length > 0
        ? this.cache.set(this.rootEpsCacheKey(tmdbId), slimRootEps, CHAIN_CACHE_TTL)
        : Promise.resolve(),
    ]);
    return chain;
  }

  async getAnimeSeasons(
    tmdbId: number,
    imdbId?: string | null,
    trace?: { add: (s: string) => void },
    tmdbSeasons?: TmdbSeasonBrief[],
    getTmdbSeasons?: () => Promise<TmdbSeasonBrief[] | undefined>,
  ): Promise<TvSeasonSummary[] | null> {
    const chain = await this.resolveChain(tmdbId, imdbId, trace, tmdbSeasons, getTmdbSeasons);
    if (chain && chain.seasons.length > 0) return chain.seasons;
    if (imdbId) {
      trace?.add(`cinemeta-fallback:${imdbId}`);
      return this.getCinemetaSeasons(imdbId);
    }
    return null;
  }

  async getAnimeSeason(
    tmdbId: number,
    seasonNumber: number,
    imdbId?: string | null,
    trace?: { add: (s: string) => void },
    tmdbSeasons?: TmdbSeasonBrief[],
  ): Promise<TvSeasonResponse | null> {
    const chain = await this.resolveChain(tmdbId, imdbId, trace, tmdbSeasons);
    if (!chain) {
      return imdbId ? this.getCinemetaSeason(imdbId, seasonNumber) : null;
    }

    const entry = chain.entries.find((e) => e.seasonNumber === seasonNumber);
    if (!entry) return null;

    const nowMs = Date.now();
    if (chain.mode === 'tvdb_grouped') {
      let rootEps = await this.cache.get<Record<string, AniZipEpisodeRaw>>(this.rootEpsCacheKey(tmdbId));
      if (!rootEps) {
        const fetched = (await fetchAniZip(`mal_id=${chain.rootMalId}`)).data;
        rootEps = slimAniZipEpisodes(fetched?.episodes);
        if (Object.keys(rootEps).length > 0) {
          await this.cache.set(this.rootEpsCacheKey(tmdbId), rootEps, CHAIN_CACHE_TTL);
        }
      }
      let episodes: TvEpisodeSummary[];

      if (entry.startAbs != null && entry.endAbs != null) {
        episodes = [];
        for (let absNum = entry.startAbs; absNum <= entry.endAbs; absNum++) {
          const epIdx = absNum - entry.startAbs + 1;
          const raw = rootEps[String(absNum)];
          episodes.push(
            mapAniZipEpisode(epIdx, raw, {
              searchTitle: chain.rootTitle,
              fallbackSeason: raw?.seasonNumber ?? seasonNumber,
              status: entry.status,
              episodesAired: entry.episodesAired,
              isContinuous: true,
              overrideAbsEp: absNum,
              nowMs,
            }),
          );
        }
      } else {
        const matching = Object.entries(rootEps)
          .filter(([k, v]) => /^\d+$/.test(k) && v.seasonNumber === seasonNumber)
          .sort((a, b) => (a[1].episodeNumber ?? Number(a[0])) - (b[1].episodeNumber ?? Number(b[0])));

        episodes = matching.map(([k, v], idx) =>
          mapAniZipEpisode(v.episodeNumber ?? idx + 1, v, {
            searchTitle: chain.rootTitle,
            fallbackSeason: seasonNumber,
            status: entry.status,
            episodesAired: entry.episodesAired,
            isContinuous: true,
            overrideAbsEp: Number(k),
            nowMs,
          }),
        );
      }

      return {
        season_number: seasonNumber,
        name: entry.seasonName || `Season ${seasonNumber}`,
        episode_count: episodes.length,
        search_title: chain.rootTitle,
        anilist_id: entry.anilistId ?? undefined,
        mal_id: entry.malId,
        kitsu_id: entry.kitsuId,
        is_continuous: true,
        episodes,
      };
    }

    let rawEps: Record<string, AniZipEpisodeRaw>;
    let seasonZip: AniZipResponse | null = null;
    if (entry.malId === chain.rootMalId) {
      const cachedRootEps = await this.cache.get<Record<string, AniZipEpisodeRaw>>(this.rootEpsCacheKey(tmdbId));
      if (cachedRootEps) {
        rawEps = cachedRootEps;
      } else {
        seasonZip = (await fetchAniZip(`mal_id=${entry.malId}`)).data;
        rawEps = seasonZip?.episodes || {};
      }
    } else {
      seasonZip = (await fetchAniZip(`mal_id=${entry.malId}`)).data;
      rawEps = seasonZip?.episodes || {};
    }
    const numericMap = new Map<number, AniZipEpisodeRaw>();
    for (const [k, v] of Object.entries(rawEps)) {
      if (/^\d+$/.test(k)) {
        const n = Number(k);
        if (n > 0) numericMap.set(n, v);
      }
    }

    const totalCount = Math.max(entry.episodeCount, numericMap.size);
    const episodes: TvEpisodeSummary[] = [];
    for (let epNum = 1; epNum <= totalCount; epNum++) {
      episodes.push(
        mapAniZipEpisode(epNum, numericMap.get(epNum), {
          searchTitle: entry.title,
          fallbackSeason: seasonNumber,
          status: entry.status,
          episodesAired: entry.episodesAired,
          nowMs,
        }),
      );
    }

    if (episodes.length === 0 && (chain.imdbId || imdbId)) {
      return this.getCinemetaSeason((chain.imdbId || imdbId)!, seasonNumber);
    }

    return {
      season_number: seasonNumber,
      name: entry.title,
      episode_count: episodes.length,
      search_title: entry.title,
      anilist_id: entry.anilistId ?? seasonZip?.mappings?.anilist_id ?? undefined,
      mal_id: entry.malId,
      kitsu_id: entry.kitsuId ?? seasonZip?.mappings?.kitsu_id ?? null,
      episodes,
    };
  }

  private async fetchCinemetaMeta(imdbId: string): Promise<any | null> {
    if (!imdbId.startsWith('tt')) return null;
    const cacheKey = `https://cache.internal/v1/cinemeta/${imdbId}`;
    const cached = await this.cache.get<any>(cacheKey);
    if (cached) return cached.missing ? null : cached;

    const data = await fetchJson<{ meta?: any }>(`${CINEMETA_BASE}/${encodeURIComponent(imdbId)}.json`);
    if (data?.meta) {
      await this.cache.set(cacheKey, data.meta, CHAIN_CACHE_TTL);
      return data.meta;
    }
    await this.cache.set(cacheKey, { missing: true }, 3600);
    return null;
  }

  private async getCinemetaSeasons(imdbId: string): Promise<TvSeasonSummary[] | null> {
    const meta = await this.fetchCinemetaMeta(imdbId);
    const videos: any[] = Array.isArray(meta?.videos) ? meta.videos : [];
    if (videos.length === 0) return null;

    const regularVideos = videos.filter((v) => typeof v?.season === 'number' && v.season > 0);
    const counts = new Map<number, number>();
    for (const v of regularVideos) {
      counts.set(v.season, (counts.get(v.season) || 0) + 1);
    }
    if (counts.size === 0) return null;

    const isContinuous = regularVideos.length >= 200;
    return Array.from(counts.keys())
      .sort((a, b) => a - b)
      .map((sNum) => ({
        season_number: sNum,
        name: `Season ${sNum}`,
        episode_count: counts.get(sNum) || 0,
        search_title: meta?.name || undefined,
        ...(isContinuous ? { is_continuous: true } : {}),
      }));
  }

  private async getCinemetaSeason(imdbId: string, seasonNumber: number): Promise<TvSeasonResponse | null> {
    const meta = await this.fetchCinemetaMeta(imdbId);
    const videos: any[] = Array.isArray(meta?.videos) ? meta.videos : [];
    const regularVideos = videos
      .filter((v) => typeof v?.season === 'number' && v.season > 0 && typeof v?.episode === 'number')
      .sort((a, b) => a.season - b.season || a.episode - b.episode);
    const isContinuous = regularVideos.length >= 200;

    const absMap = new Map<string, number>();
    if (isContinuous) {
      regularVideos.forEach((v, idx) => absMap.set(`${v.season}:${v.episode}`, idx + 1));
    }

    const matching = videos
      .filter((v) => v?.season === seasonNumber && typeof v?.episode === 'number')
      .sort((a, b) => a.episode - b.episode);
    if (matching.length === 0) return null;

    const nowMs = Date.now();
    const episodes: TvEpisodeSummary[] = matching.map((v) => {
      const airDate = typeof v.released === 'string' && v.released ? v.released.slice(0, 10) : null;
      const absEp = isContinuous ? absMap.get(`${seasonNumber}:${v.episode}`) : undefined;
      return {
        episode_number: v.episode,
        name: v.name || v.title || `Episode ${v.episode}`,
        overview: v.overview || '',
        still_path: v.thumbnail || null,
        air_date: airDate,
        runtime: null,
        is_released: airDate ? new Date(airDate).getTime() <= nowMs : true,
        search_title: meta?.name || undefined,
        tvdb_season: seasonNumber,
        tvdb_episode: v.episode,
        ...(absEp ? { absolute_episode: absEp } : {}),
      };
    });

    return {
      season_number: seasonNumber,
      name: `Season ${seasonNumber}`,
      episode_count: episodes.length,
      search_title: meta?.name || undefined,
      ...(isContinuous ? { is_continuous: true } : {}),
      episodes,
    };
  }
}
