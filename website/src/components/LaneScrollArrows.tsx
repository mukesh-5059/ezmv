import type { RefObject } from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';

interface LaneScrollArrowsProps {
  scrollerRef: RefObject<HTMLElement | null>;
  label: string;
}

export function LaneScrollArrows({ scrollerRef, label }: LaneScrollArrowsProps) {
  function scrollByDir(dir: -1 | 1) {
    const el = scrollerRef.current;
    if (!el) return;
    el.scrollBy({ left: dir * Math.max(400, el.clientWidth * 0.78), behavior: 'smooth' });
  }

  return (
    <>
      <button
        type="button"
        aria-label={`Scroll ${label} left`}
        onClick={() => scrollByDir(-1)}
        className="hidden md:flex h-9 w-9 lg:h-7 lg:w-7 items-center justify-center rounded-md bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white active:scale-[0.95] cursor-pointer"
      >
        <ChevronLeft className="h-4 w-4" />
      </button>
      <button
        type="button"
        aria-label={`Scroll ${label} right`}
        onClick={() => scrollByDir(1)}
        className="hidden md:flex h-9 w-9 lg:h-7 lg:w-7 items-center justify-center rounded-md bg-[#131418] border border-[#1C1D24] text-[#9E9EA7] hover:text-white active:scale-[0.95] cursor-pointer"
      >
        <ChevronRight className="h-4 w-4" />
      </button>
    </>
  );
}
