import { useNavigate } from 'react-router-dom';
import { User } from 'lucide-react';

interface ActorPosterCardProps {
  tmdbId: number;
  name?: string;
  profilePath?: string | null;
}

export function ActorPosterCard({ tmdbId, name, profilePath }: ActorPosterCardProps) {
  const navigate = useNavigate();
  const displayName = name || `Actor #${tmdbId}`;

  function openActor() {
    navigate(`/actor/${tmdbId}`, {
      state: {
        actor: {
          tmdb_id: tmdbId,
          name: name || 'Actor',
          biography: '',
          profile_path: profilePath ?? null,
        },
      },
    });
  }

  return (
    <div className="group text-left flex flex-col gap-1.5 sm:gap-2 w-full">
      <button
        type="button"
        onClick={openActor}
        aria-label={displayName}
        data-silk-platform=""
        className="relative aspect-[2/3] w-full overflow-hidden rounded-xl bg-[#131418] border border-[#1C1D24] transition-transform duration-200 ease-out group-hover:-translate-y-0.5 group-hover:border-[#30323E] focus-visible:outline-none focus-visible:border-white cursor-pointer active:scale-[0.98]"
      >
        {profilePath ? (
          <img
            src={profilePath}
            alt={displayName}
            loading="lazy"
            decoding="async"
            className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-[1.03]"
          />
        ) : (
          <div className="h-full w-full flex items-center justify-center bg-[#0E1015]">
            <User className="h-10 w-10 text-[#6E717E]" />
          </div>
        )}
      </button>
      <button
        type="button"
        onClick={openActor}
        className="text-left px-0.5 truncate text-[13px] md:text-sm font-semibold leading-snug text-white group-hover:text-[#E0E0E6] cursor-pointer"
      >
        {displayName}
      </button>
    </div>
  );
}
