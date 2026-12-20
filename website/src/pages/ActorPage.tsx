import { useEffect, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { ArrowLeft, Heart, User } from 'lucide-react';
import type { ActorSummary, PersonDetailsResponse } from '../types';
import { apiClient } from '../lib/apiClient';
import { storage } from '../lib/storage';
import { MediaCard } from '../components/MediaCard';

export function ActorPage() {
  const { tmdbId: tmdbIdParam = '' } = useParams<{ tmdbId: string }>();
  const tmdbId = Number(tmdbIdParam);
  const location = useLocation();
  const navigate = useNavigate();
  const initialActor = (location.state as { actor?: ActorSummary } | null)?.actor;

  const [person, setPerson] = useState<PersonDetailsResponse | null>(null);
  const [isFavorite, setIsFavorite] = useState(false);
  const [tab, setTab] = useState<'popular' | 'recent'>('popular');
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let active = true;
    async function load() {
      setLoading(true);
      try {
        const [details, fav] = await Promise.all([
          apiClient.getPersonDetails(tmdbId),
          storage.isActorFavorite(tmdbId),
        ]);
        if (!active) return;
        setPerson(details);
        setIsFavorite(fav);
      } finally {
        if (active) setLoading(false);
      }
    }
    load();
    return () => {
      active = false;
    };
  }, [tmdbId]);

  const name = person?.name || initialActor?.name || 'Actor';
  const profile = person?.profile_path || initialActor?.profile_path;
  const bio = person?.biography || initialActor?.biography || '';
  const list = tab === 'popular' ? person?.popular || [] : person?.recent || [];

  async function toggleFavorite() {
    const next = await storage.toggleFavoriteActor(tmdbId, name, profile);
    setIsFavorite(next);
  }

  return (
    <div className="px-3.5 sm:px-7 py-4 sm:py-6 space-y-5 sm:space-y-8">
      <button
        type="button"
        onClick={() => navigate(-1)}
        className="inline-flex min-h-[40px] sm:min-h-[44px] items-center gap-2 rounded-xl bg-[#131418] border border-[#1C1D24] px-3.5 sm:px-4 py-2 text-xs sm:text-sm font-semibold text-[#E0E0E6] hover:bg-[#1C1D24] hover:text-white active:scale-[0.97] cursor-pointer"
      >
        <ArrowLeft className="h-4 w-4" />
        <span>Back</span>
      </button>

      <div className="space-y-3 sm:space-y-0 sm:flex sm:flex-row sm:gap-6 sm:items-start">
        <div className="flex items-center gap-4 sm:block">
          <div className="h-20 w-20 sm:h-36 sm:w-36 rounded-2xl overflow-hidden bg-[#131418] border border-[#1C1D24] shrink-0 flex items-center justify-center">
            {profile ? (
              <img
                src={profile}
                alt={name}
                width={144}
                height={144}
                fetchPriority="high"
                decoding="async"
                className="h-full w-full object-cover"
              />
            ) : (
              <User className="h-8 w-8 sm:h-12 sm:w-12 text-[#6E717E]" />
            )}
          </div>
          <div className="sm:hidden min-w-0 flex-1 space-y-2">
            <h1 className="text-xl font-extrabold text-white line-clamp-2">{name}</h1>
            <button
              type="button"
              onClick={toggleFavorite}
              className={`inline-flex min-h-[38px] items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold border active:scale-[0.97] cursor-pointer ${
                isFavorite
                  ? 'bg-[#E50914]/15 border-[#E50914] text-[#E50914]'
                  : 'bg-[#131418] border-[#252730] text-[#E0E0E6]'
              }`}
            >
              <Heart className={`h-3.5 w-3.5 ${isFavorite ? 'fill-current' : ''}`} />
              <span>{isFavorite ? 'Favorited' : 'Favorite'}</span>
            </button>
          </div>
        </div>

        <div className="space-y-3 max-w-2xl">
          <div className="hidden sm:flex flex-wrap items-center gap-3">
            <h1 className="text-3xl font-extrabold text-white">{name}</h1>
            <button
              type="button"
              onClick={toggleFavorite}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold border active:scale-[0.97] cursor-pointer ${
                isFavorite
                  ? 'bg-[#E50914]/15 border-[#E50914] text-[#E50914]'
                  : 'bg-[#131418] border-[#252730] text-[#E0E0E6]'
              }`}
            >
              <Heart className={`h-3.5 w-3.5 ${isFavorite ? 'fill-current' : ''}`} />
              <span>{isFavorite ? 'Favorited' : 'Favorite'}</span>
            </button>
          </div>
          {bio && <p className="text-[13px] sm:text-sm text-[#9E9EA7] leading-relaxed line-clamp-3 sm:line-clamp-4">{bio}</p>}
        </div>
      </div>

      <div className="space-y-4">
        <div className="grid grid-cols-2 sm:inline-flex w-full sm:w-auto rounded-lg bg-[#131418] border border-[#1C1D24] p-1 gap-1">
          <button
            type="button"
            onClick={() => setTab('popular')}
            className={`min-h-[40px] sm:min-h-0 px-4 py-1.5 rounded-md text-xs sm:text-sm font-semibold cursor-pointer ${
              tab === 'popular' ? 'bg-[#E50914] text-white' : 'text-[#9E9EA7] hover:text-white'
            }`}
          >
            Popular ({person?.popular.length ?? 0})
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

        {loading ? (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5 animate-pulse">
            {Array.from({ length: 6 }).map((_, i) => (
              <div key={i} className="aspect-[2/3] rounded-xl bg-[#131418]" />
            ))}
          </div>
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,minmax(176px,1fr))] gap-3 sm:gap-5">
            {list.map((m) => (
              <MediaCard key={`${m.media_type}:${m.tmdb_id || m.imdb_id}`} movie={m} />
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
