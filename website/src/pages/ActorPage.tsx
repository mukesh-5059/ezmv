import { useEffect, useMemo, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { ArrowLeft, Calendar, ExternalLink, Heart, ListVideo, MapPin, Star, User } from 'lucide-react';
import type { ActorSummary, MediaType, PersonDetailsResponse, TraktListSummary, TraktPersonDetails } from '../types';
import { apiClient } from '../lib/apiClient';
import { traktClient } from '../lib/traktClient';
import { storage } from '../lib/storage';
import { MediaCard } from '../components/MediaCard';

function formatDateWithAge(birthday: string | null, death: string | null): string | null {
  if (!birthday) return null;
  const birthYear = Number(birthday.slice(0, 4));
  if (!birthYear) return birthday;
  const parsedBirth = Date.parse(birthday);
  const formatted = Number.isNaN(parsedBirth)
    ? birthday
    : new Date(parsedBirth).toLocaleDateString('en-US', { year: 'numeric', month: 'short', day: 'numeric', timeZone: 'UTC' });
  if (death) return `${formatted} – ${death.slice(0, 4)}`;
  const now = new Date();
  const birthDate = new Date(birthday);
  let age = now.getUTCFullYear() - birthDate.getUTCFullYear();
  const m = now.getUTCMonth() - birthDate.getUTCMonth();
  if (m < 0 || (m === 0 && now.getUTCDate() < birthDate.getUTCDate())) age--;
  return age > 0 && age < 120 ? `${formatted} (${age})` : formatted;
}

function buildSocialLinks(person: TraktPersonDetails | null): { label: string; href: string }[] {
  if (!person) return [];
  const links: { label: string; href: string }[] = [];
  const social = person.socialIds;
  if (social?.wikipedia) {
    const lang = social.wikipedia_language || 'en';
    links.push({ label: 'Wikipedia', href: `https://${encodeURIComponent(lang)}.wikipedia.org/wiki/${encodeURIComponent(social.wikipedia)}` });
  }
  if (social?.instagram) links.push({ label: 'Instagram', href: `https://instagram.com/${encodeURIComponent(social.instagram)}` });
  if (social?.twitter) links.push({ label: 'X', href: `https://x.com/${encodeURIComponent(social.twitter)}` });
  if (social?.youtube) links.push({ label: 'YouTube', href: `https://youtube.com/${encodeURIComponent(social.youtube)}` });
  if (person.homepage && /^https?:\/\//i.test(person.homepage)) {
    links.push({ label: 'Website', href: person.homepage });
  }
  return links;
}

export function ActorPage() {
  const { tmdbId: tmdbIdParam = '' } = useParams<{ tmdbId: string }>();
  const tmdbId = Number(tmdbIdParam);
  const location = useLocation();
  const navigate = useNavigate();
  const routeState = location.state as { actor?: ActorSummary; traktPerson?: TraktPersonDetails } | null;
  const initialActor = routeState?.actor;
  const initialTrakt = routeState?.traktPerson ?? null;

  const [person, setPerson] = useState<PersonDetailsResponse | null>(null);
  const [traktPerson, setTraktPerson] = useState<TraktPersonDetails | null>(initialTrakt);
  const [personLists, setPersonLists] = useState<TraktListSummary[]>([]);
  const [isFavorite, setIsFavorite] = useState(false);
  const [bioExpanded, setBioExpanded] = useState(false);
  const [tab, setTab] = useState<'popular' | 'recent'>('popular');
  const [mediaFilter, setMediaFilter] = useState<'all' | MediaType>('all');
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    setTraktPerson(initialTrakt);
    setPersonLists([]);
    setBioExpanded(false);
    setMediaFilter('all');
  }, [tmdbId, initialTrakt]);

  useEffect(() => {
    if (!tmdbId) return;
    storage.isActorFavorite(tmdbId).then(setIsFavorite).catch(() => {});
  }, [tmdbId]);

  useEffect(() => {
    const controller = new AbortController();
    let active = true;
    async function load() {
      setLoading(true);
      try {
        const [details, traktData] = await Promise.all([
          apiClient.getPersonDetails(tmdbId).catch(() => null),
          initialTrakt ? Promise.resolve(initialTrakt) : traktClient.lookupPersonByTmdb(tmdbId, controller.signal).catch(() => null),
        ]);
        if (!active) return;
        setPerson(details);
        if (traktData) setTraktPerson(traktData);
      } finally {
        if (active) setLoading(false);
      }
    }
    load();
    return () => {
      active = false;
      controller.abort();
    };
  }, [tmdbId, initialTrakt]);

  useEffect(() => {
    const idOrSlug = traktPerson?.slug || traktPerson?.traktId;
    if (!idOrSlug) return;
    const controller = new AbortController();
    traktClient
      .getPersonLists(idOrSlug, 1, controller.signal)
      .then((res) => {
        if (!controller.signal.aborted) setPersonLists(res.items);
      })
      .catch(() => {});
    return () => controller.abort();
  }, [traktPerson?.slug, traktPerson?.traktId]);

  const name = person?.name || traktPerson?.name || initialActor?.name || 'Actor';
  const profile = person?.profile_path || traktPerson?.headshot || initialActor?.profile_path || null;
  const fanart = traktPerson?.fanart || null;
  const bio = useMemo(() => {
    const candidates = [traktPerson?.biography, person?.biography, initialActor?.biography, traktPerson?.summary]
      .map((s) => (s || '').trim())
      .filter(Boolean);
    if (candidates.length === 0) return '';
    return candidates.sort((a, b) => b.length - a.length)[0];
  }, [traktPerson?.biography, traktPerson?.summary, person?.biography, initialActor?.biography]);

  const bornText = formatDateWithAge(traktPerson?.birthday ?? null, traktPerson?.death ?? null);
  const displayedBio = !bioExpanded && bio.length > 240 ? `${bio.slice(0, 240).trimEnd()}…` : bio;
  const socialLinks = useMemo(() => buildSocialLinks(traktPerson), [traktPerson]);
  const rawList = tab === 'popular' ? person?.popular || [] : person?.recent || [];
  const hasMovies = rawList.some((m) => m.media_type === 'movie');
  const hasTv = rawList.some((m) => m.media_type === 'tv');
  const list = mediaFilter === 'all' ? rawList : rawList.filter((m) => m.media_type === mediaFilter);

  async function handleToggleFavorite() {
    if (!tmdbId) return;
    const next = await storage.toggleFavoriteActor(tmdbId, name, profile);
    setIsFavorite(next);
  }

  return (
    <div className="relative">
      {fanart && (
        <div className="pointer-events-none absolute inset-x-0 top-0 h-64 sm:h-80 overflow-hidden">
          <img
            src={fanart}
            alt=""
            aria-hidden="true"
            data-silk-protect=""
            className="h-full w-full object-cover opacity-20 blur-sm scale-105"
          />
          <div className="absolute inset-0 bg-gradient-to-b from-[#07080B]/40 via-[#07080B]/80 to-[#07080B]" />
        </div>
      )}

      <div className="relative px-3.5 sm:px-7 py-4 sm:py-6 space-y-5 sm:space-y-8">
        <div className="flex items-center justify-between gap-3">
          <button
            type="button"
            onClick={() => navigate(-1)}
            className="inline-flex min-h-[40px] sm:min-h-[44px] items-center gap-2 rounded-xl bg-[#131418]/90 border border-[#1C1D24] px-3.5 sm:px-4 py-2 text-xs sm:text-sm font-semibold text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white active:scale-[0.97] cursor-pointer"
          >
            <ArrowLeft className="h-4 w-4" />
            <span>Back</span>
          </button>

          <button
            type="button"
            onClick={handleToggleFavorite}
            aria-pressed={isFavorite}
            className={`inline-flex min-h-[40px] sm:min-h-[44px] items-center gap-2 rounded-xl border px-3.5 sm:px-4 py-2 text-xs sm:text-sm font-semibold active:scale-[0.97] cursor-pointer transition-colors ${
              isFavorite
                ? 'bg-[#E50914] border-[#E50914] text-white'
                : 'bg-[#131418]/90 border-[#1C1D24] text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white'
            }`}
          >
            <Heart className={`h-4 w-4 ${isFavorite ? 'fill-current' : ''}`} />
            <span>{isFavorite ? 'Favorited' : 'Favorite'}</span>
          </button>
        </div>

        <div className="space-y-3 sm:space-y-0 sm:flex sm:flex-row sm:gap-6 sm:items-start">
          <div className="flex items-center gap-4 sm:block">
            <div className="h-24 w-24 sm:h-40 sm:w-40 rounded-2xl overflow-hidden bg-[#131418] ring-1 ring-inset ring-[#1C1D24] shrink-0 flex items-center justify-center">
              {profile ? (
                <img
                  src={profile}
                  alt={name}
                  width={160}
                  height={160}
                  fetchPriority="high"
                  decoding="async"
                  data-silk-platform=""
                  className="h-full w-full object-cover"
                />
              ) : (
                <User className="h-8 w-8 sm:h-12 sm:w-12 text-[#6E717E]" />
              )}
            </div>
            <div className="sm:hidden min-w-0 flex-1 space-y-1">
              <h1 className="text-xl font-extrabold text-white line-clamp-2">{name}</h1>
              {traktPerson?.knownForDepartment && (
                <span className="inline-block rounded-md bg-[#1C1D24] px-2 py-0.5 text-[11px] font-semibold capitalize text-[#E0E0E6]">
                  {traktPerson.knownForDepartment}
                </span>
              )}
            </div>
          </div>

          <div className="space-y-3 max-w-2xl">
            <div className="hidden sm:flex sm:items-center sm:gap-3 sm:flex-wrap">
              <h1 className="text-3xl font-extrabold text-white">{name}</h1>
              {traktPerson?.knownForDepartment && (
                <span className="rounded-md bg-[#1C1D24] border border-[#252730] px-2.5 py-0.5 text-xs font-semibold capitalize text-[#E0E0E6]">
                  {traktPerson.knownForDepartment}
                </span>
              )}
            </div>

            {(bornText || traktPerson?.birthplace) && (
              <div className="flex flex-wrap items-center gap-x-4 gap-y-1.5 text-xs sm:text-sm text-[#9E9EA7]">
                {bornText && (
                  <span className="inline-flex items-center gap-1.5">
                    <Calendar className="h-3.5 w-3.5 text-[#E50914] shrink-0" />
                    <span>{bornText}</span>
                  </span>
                )}
                {traktPerson?.birthplace && (
                  <span className="inline-flex items-center gap-1.5">
                    <MapPin className="h-3.5 w-3.5 text-[#E50914] shrink-0" />
                    <span>{traktPerson.birthplace}</span>
                  </span>
                )}
              </div>
            )}

            {bio && (
              <div className="space-y-1">
                <p className="text-[13px] sm:text-sm text-[#9E9EA7] leading-relaxed whitespace-pre-line">
                  {displayedBio}
                </p>
                {bio.length > 240 && (
                  <button
                    type="button"
                    onClick={() => setBioExpanded((v) => !v)}
                    className="text-xs font-semibold text-white hover:text-[#E50914] cursor-pointer"
                  >
                    {bioExpanded ? 'Show less' : 'Read more'}
                  </button>
                )}
              </div>
            )}

            {socialLinks.length > 0 && (
              <div className="flex flex-wrap items-center gap-2 pt-0.5">
                {socialLinks.map((link) => (
                  <a
                    key={link.label}
                    href={link.href}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex items-center gap-1 rounded-lg bg-[#131418] border border-[#1C1D24] px-2.5 py-1 text-xs font-medium text-[#E0E0E6] hover:border-[#30323E] hover:text-white"
                  >
                    <span>{link.label}</span>
                    <ExternalLink className="h-3 w-3 text-[#6E717E]" />
                  </a>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="space-y-4">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div className="grid grid-cols-2 sm:inline-flex w-full sm:w-auto rounded-lg bg-[#131418] ring-1 ring-inset ring-[#1C1D24] p-1 gap-1">
              <button
                type="button"
                onClick={() => setTab('popular')}
                className={`min-h-[40px] sm:min-h-0 px-4 py-1.5 rounded-md text-xs sm:text-sm font-semibold cursor-pointer ${
                  tab === 'popular' ? 'bg-[#E50914] text-white' : 'text-[#9E9EA7] hover:text-white'
                }`}
              >
                Top Rated ({person?.popular.length ?? 0})
              </button>
              <button
                type="button"
                onClick={() => setTab('recent')}
                className={`min-h-[40px] sm:min-h-0 px-4 py-1.5 rounded-md text-xs sm:text-sm font-semibold cursor-pointer ${
                  tab === 'recent' ? 'bg-[#E50914] text-white' : 'text-[#9E9EA7] hover:text-white'
                }`}
              >
                Recent ({person?.recent.length ?? 0})
              </button>
            </div>

            {hasMovies && hasTv && (
              <div className="inline-flex self-start rounded-lg bg-[#131418] ring-1 ring-inset ring-[#1C1D24] p-1 gap-1">
                {(
                  [
                    ['all', 'All'],
                    ['movie', 'Movies'],
                    ['tv', 'TV'],
                  ] as const
                ).map(([value, label]) => (
                  <button
                    key={value}
                    type="button"
                    onClick={() => setMediaFilter(value)}
                    className={`px-3 py-1 rounded-md text-xs font-semibold cursor-pointer ${
                      mediaFilter === value ? 'bg-[#252730] text-white' : 'text-[#9E9EA7] hover:text-white'
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            )}
          </div>

          {loading ? (
            <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5 animate-pulse">
              {Array.from({ length: 6 }).map((_, i) => (
                <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
              ))}
            </div>
          ) : list.length === 0 ? (
            <div className="rounded-xl bg-[#131418] border border-[#1C1D24] py-12 text-center text-sm text-[#9E9EA7]">
              No playable titles found in catalog for this person yet.
            </div>
          ) : (
            <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5">
              {list.map((m) => (
                <MediaCard key={`${m.media_type}:${m.tmdb_id || m.imdb_id}`} movie={m} />
              ))}
            </div>
          )}
        </div>

        {personLists.length > 0 && (
          <section className="space-y-3 pt-2">
            <h2 className="text-base sm:text-lg font-bold text-white">Curated Lists Featuring {name}</h2>
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3 sm:gap-4">
              {personLists.map((l) => (
                <button
                  key={l.id}
                  type="button"
                  onClick={() => navigate(`/list/${l.id}`, { state: { list: l } })}
                  className="relative text-left rounded-xl bg-[#131418] border border-[#1C1D24] p-4 hover:border-[#30323E] transition-colors space-y-2 cursor-pointer"
                >
                  <div className="flex items-start justify-between gap-2">
                    <div className="flex items-center gap-2 min-w-0">
                      <ListVideo className="h-4 w-4 text-[#E50914] shrink-0" />
                      <span className="truncate text-sm font-bold text-white">{l.name}</span>
                    </div>
                    <span className="inline-flex items-center gap-1 text-xs text-[#9E9EA7] tabular-nums shrink-0">
                      <Star className="h-3 w-3 text-[#E50914]" />
                      {l.likes}
                    </span>
                  </div>
                  {l.description && <p className="text-xs text-[#9E9EA7] line-clamp-2">{l.description}</p>}
                  <div className="text-xs text-[#6E717E] tabular-nums">
                    {l.item_count} titles{l.user_name ? ` · by ${l.user_name}` : ''}
                  </div>
                  <div aria-hidden="true" data-silk-platform="" className="pointer-events-none absolute inset-x-0 bottom-0 h-px" />
                </button>
              ))}
            </div>
          </section>
        )}
      </div>
    </div>
  );
}
