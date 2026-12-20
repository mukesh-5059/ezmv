import { useEffect, type ReactNode } from 'react';
import { X } from 'lucide-react';
import { useSheetDrag } from '../lib/useSheetDrag';

interface MobileFilterSheetProps {
  open: boolean;
  onClose: () => void;
  onReset?: () => void;
  hasActiveFilters?: boolean;
  title?: string;
  hideFooter?: boolean;
  children: ReactNode;
}

export function MobileFilterSheet({
  open,
  onClose,
  onReset,
  hasActiveFilters,
  title = 'Filters',
  hideFooter = false,
  children,
}: MobileFilterSheetProps) {
  const { dragY, dragging, handleProps } = useSheetDrag({
    isOpen: open,
    onClose,
    expandable: false,
    mobileOnlyBelowSm: false,
  });

  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div className="md:hidden fixed inset-0 z-50 flex flex-col justify-end">
      <div onClick={onClose} aria-hidden="true" className="absolute inset-0 bg-black/65" />
      <div
        role="dialog"
        aria-modal="true"
        aria-label={title}
        style={dragging && dragY !== null ? { transform: `translateY(${dragY}px)` } : undefined}
        className={`relative z-10 rounded-t-2xl bg-[#0E1015] border-t border-[#1C1D24] pb-[max(1rem,env(safe-area-inset-bottom))] pl-[env(safe-area-inset-left)] pr-[env(safe-area-inset-right)] flex flex-col max-h-[82dvh] ${
          dragging ? 'transition-none' : 'transition-transform duration-200 ease-out'
        }`}
      >
        <div {...handleProps} className="touch-none select-none shrink-0">
          <div className="flex justify-center pt-2.5">
            <div className="h-1 w-10 rounded-full bg-[#30323E]" />
          </div>
          <div className="flex items-center justify-between px-4 py-3 border-b border-[#1C1D24]">
            <h2 className="text-base font-bold text-white">{title}</h2>
            <div className="flex items-center gap-2">
              {hasActiveFilters && onReset && (
                <button
                  type="button"
                  onClick={onReset}
                  className="min-h-[36px] px-2.5 text-xs font-semibold text-[#E50914] cursor-pointer"
                >
                  Reset
                </button>
              )}
              <button
                type="button"
                onClick={onClose}
                aria-label="Close filters"
                className="flex h-9 w-9 items-center justify-center rounded-lg text-[#9E9EA7] hover:bg-[#1C1D24] hover:text-white cursor-pointer"
              >
                <X className="h-5 w-5" />
              </button>
            </div>
          </div>
        </div>
        <div className="p-4 space-y-3.5 overflow-y-auto overscroll-y-contain touch-pan-y">{children}</div>
        {!hideFooter && (
          <div className="px-4 pt-1">
            <button
              type="button"
              onClick={onClose}
              className="w-full h-11 rounded-xl bg-[#E50914] text-sm font-bold text-white hover:bg-[#FF3B30] active:scale-[0.98] cursor-pointer"
            >
              Done
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
