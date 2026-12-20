import { memo, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Check, Star } from 'lucide-react';
import type { MovieSummary } from '../types';
import { cacheMovieSummary } from '../lib/movieCache';
import { tmdbSize, tmdbSrcSet } from '../lib/tmdbImage';

interface MediaCardProps {
  movie: MovieSummary;
  isWatched?: boolean;
  progressRatio?: number;
  subtitle?: string;
  onClick?: () => void;
}

export const MediaCard = memo(function MediaCard({ movie, isWatched, progressRatio, subtitle, onClick }: MediaCardProps) {
  const navigate = useNavigate();
  const [imgFailed, setImgFailed] = useState(false);

  useEffect(() => {
    setImgFailed(false);
  }, [movie.poster_path]);

  function handleClick() {
    cacheMovieSummary(movie);
    if (onClick) {
      onClick();
      return;
    }
    if (movie.tmdb_id && movie.tmdb_id > 0) {
      navigate(`/details/${movie.media_type}/${movie.tmdb_id}`, { state: { movie } });
    }
  }

  const year = movie.release_date?.slice(0, 4);
  const posterSrc = tmdbSize(movie.poster_path, 'w185');
  const posterSrcSet = tmdbSrcSet(movie.poster_path, [185, 342]);

  return (
    <button
      type="button"
      onClick={handleClick}
      className="group text-left flex flex-col gap-1.5 sm:gap-2 w-full cursor-pointer focus:outline-none active:scale-[0.98] transition-transform duration-150"
    >
      <div className="relative aspect-[2/3] w-full overflow-hidden rounded-xl bg-[#131418] border border-[#1C1D24] transition-transform duration-200 ease-out group-hover:-translate-y-0.5 group-hover:border-[#30323E] group-focus-visible:border-white">
        {movie.poster_path && !imgFailed ? (
          <img
            src={posterSrc}
            srcSet={posterSrcSet}
            sizes="(max-width: 640px) 42vw, 188px"
            alt={movie.title}
            width={342}
            height={513}
            loading="lazy"
            decoding="async"
            onError={() => setImgFailed(true)}
            className="h-full w-full object-cover text-transparent transition-transform duration-300 group-hover:scale-[1.03]"
          />
        ) : (
          <div className="h-full w-full flex items-center justify-center p-3 text-center text-xs font-semibold text-[#9E9EA7]">
            {movie.title}
          </div>
        )}

        <div className="pointer-events-none absolute inset-x-0 bottom-0 h-20 bg-gradient-to-t from-[#07080B]/90 via-[#07080B]/30 to-transparent" />

        {movie.rating_score > 0 && (
          <div className="absolute top-2 left-2 inline-flex items-center gap-1 rounded-md bg-[#07080B]/85 px-1.5 py-0.5 text-xs font-bold text-[#E0E0E6] tabular-nums">
            <Star className="h-3 w-3 text-[#E50914] fill-[#E50914]" />
            <span>{movie.rating_score.toFixed(1)}</span>
          </div>
        )}

        {isWatched && (
          <div
            title="Watched"
            className="absolute top-2 right-2 flex h-5 w-5 items-center justify-center rounded-full bg-[#E50914] text-white"
          >
            <Check className="h-3 w-3" strokeWidth={3} />
          </div>
        )}

        {progressRatio !== undefined && progressRatio > 0 && (
          <div className="absolute inset-x-0 bottom-0 h-1 bg-[#252730]">
            <div
              className="h-full bg-[#E50914]"
              style={{ width: `${Math.min(100, Math.max(4, Math.round(progressRatio * 100)))}%` }}
            />
          </div>
        )}
      </div>

      <div className="min-w-0 px-0.5">
        <div className="line-clamp-2 md:truncate text-[13px] md:text-sm font-semibold leading-snug text-white group-hover:text-[#E0E0E6]">
          {movie.title}
        </div>
        <div className="mt-0.5 truncate text-xs text-[#9E9EA7] tabular-nums">
          {subtitle || [year, movie.media_type === 'tv' ? 'Series' : 'Movie'].filter(Boolean).join(' · ')}
        </div>
      </div>
    </button>
  );
});
