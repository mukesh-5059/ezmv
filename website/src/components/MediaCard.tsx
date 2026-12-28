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
    const { list_entry_id: _le, trakt_type: _tt, season_number: seasonNum, episode_number: episodeNum, episode_title: _et, ...cleanMovie } = movie;
    cacheMovieSummary(cleanMovie);
    if (onClick) {
      onClick();
      return;
    }
    if (movie.tmdb_id && movie.tmdb_id > 0) {
      const params = new URLSearchParams();
      if (seasonNum !== undefined) params.set('season', String(seasonNum));
      if (episodeNum !== undefined) params.set('episode', String(episodeNum));
      const qs = params.toString();
      navigate(`/details/${movie.media_type}/${movie.tmdb_id}${qs ? `?${qs}` : ''}`, {
        state: {
          movie: cleanMovie,
          ...(seasonNum !== undefined ? { season: seasonNum } : {}),
          ...(episodeNum !== undefined ? { episode: episodeNum } : {}),
        },
      });
    }
  }

  const year = movie.release_date?.slice(0, 4);
  const posterSrc = tmdbSize(movie.poster_path, 'w185');
  const posterSrcSet = tmdbSrcSet(movie.poster_path, [185, 342]);

  const isSeasonEntry = movie.trakt_type === 'season' && movie.season_number !== undefined;
  const isEpisodeEntry = movie.trakt_type === 'episode' && movie.episode_number !== undefined;
  const scopePill = isEpisodeEntry
    ? movie.season_number !== undefined
      ? `S${movie.season_number} · E${movie.episode_number}`
      : `E${movie.episode_number}`
    : isSeasonEntry
      ? `S${movie.season_number}`
      : null;
  const primaryTitle = isEpisodeEntry
    ? movie.episode_title?.trim() || `Episode ${movie.episode_number}`
    : isSeasonEntry
      ? movie.season_number === 0
        ? 'Specials'
        : `Season ${movie.season_number}`
      : movie.title;
  const defaultSub = isSeasonEntry || isEpisodeEntry
    ? movie.title
    : [year, movie.media_type === 'tv' ? 'Series' : 'Movie'].filter(Boolean).join(' · ');
  const hasProgress = progressRatio !== undefined && progressRatio > 0;

  return (
    <div className="group text-left flex flex-col gap-1.5 sm:gap-2 w-full">
      <button
        type="button"
        onClick={handleClick}
        aria-label={primaryTitle}
        data-silk-platform=""
        className="relative aspect-[2/3] w-full overflow-hidden rounded-xl bg-[#131418] border border-[#1C1D24] transition-transform duration-200 ease-out group-hover:-translate-y-0.5 group-hover:border-[#30323E] focus-visible:outline-none focus-visible:border-white cursor-pointer active:scale-[0.98]"
      >
        {movie.poster_path && !imgFailed ? (
          <img
            src={posterSrc}
            srcSet={posterSrcSet}
            sizes="(max-width: 640px) 42vw, 188px"
            alt={primaryTitle}
            width={342}
            height={513}
            loading="lazy"
            decoding="async"
            onError={() => setImgFailed(true)}
            className="h-full w-full object-cover text-transparent transition-transform duration-300 group-hover:scale-[1.03]"
          />
        ) : (
          <div className="h-full w-full flex items-center justify-center p-3 text-center text-xs font-semibold text-[#9E9EA7]">
            {primaryTitle}
          </div>
        )}

        <div className="pointer-events-none absolute inset-x-0 bottom-0 h-20 bg-gradient-to-t from-[#07080B]/90 via-[#07080B]/30 to-transparent" />

        {movie.rating_score > 0 && (
          <div className="absolute top-2 left-2 inline-flex items-center gap-1 rounded-md bg-[#07080B]/85 px-1.5 py-0.5 text-xs font-bold text-[#E0E0E6] tabular-nums">
            <Star className="h-3 w-3 text-[#E50914] fill-[#E50914]" />
            <span>{movie.rating_score.toFixed(1)}</span>
          </div>
        )}

        {scopePill && (
          <div
            className={`absolute left-2 inline-flex items-center rounded-md bg-[#07080B]/85 border border-white/15 px-1.5 py-0.5 text-xs font-bold text-[#E0E0E6] tabular-nums ${
              hasProgress ? 'bottom-3' : 'bottom-2'
            }`}
          >
            {scopePill}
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

        {hasProgress && (
          <div className="absolute inset-x-0 bottom-0 h-1 bg-[#252730]">
            <div
              className="h-full bg-[#E50914]"
              style={{ width: `${Math.min(100, Math.max(4, Math.round(progressRatio * 100)))}%` }}
            />
          </div>
        )}
      </button>

      <div onClick={handleClick} className="min-w-0 px-0.5 cursor-pointer">
        <div className="line-clamp-2 md:truncate text-[13px] md:text-sm font-semibold leading-snug text-white group-hover:text-[#E0E0E6]">
          {primaryTitle}
        </div>
        <div className="mt-0.5 truncate text-xs text-[#9E9EA7] tabular-nums">
          {subtitle || defaultSub}
        </div>
      </div>
    </div>
  );
});
