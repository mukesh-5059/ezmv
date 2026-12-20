import { useCallback, useEffect, useRef, useState, type PointerEvent } from 'react';

interface UseSheetDragOptions {
  isOpen: boolean;
  onClose: () => void;
  expandable?: boolean;
  mobileOnlyBelowSm?: boolean;
}

export function useSheetDrag({
  isOpen,
  onClose,
  expandable = false,
  mobileOnlyBelowSm = true,
}: UseSheetDragOptions) {
  const [expanded, setExpanded] = useState(false);
  const sheetRef = useRef<HTMLDivElement | null>(null);
  const startRef = useRef<{ y: number; time: number; pointerId: number } | null>(null);

  const resetSheetTransform = useCallback(() => {
    const el = sheetRef.current;
    if (!el) return;
    el.style.transition = '';
    el.style.transform = '';
  }, []);

  useEffect(() => {
    if (!isOpen) {
      setExpanded(false);
      startRef.current = null;
      resetSheetTransform();
    }
  }, [isOpen, resetSheetTransform]);

  function onPointerDown(e: PointerEvent<HTMLElement>) {
    if (mobileOnlyBelowSm && window.innerWidth >= 640) return;
    if ((e.target as HTMLElement).closest('button, a, input, select')) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    startRef.current = { y: e.clientY, time: performance.now(), pointerId: e.pointerId };
    if (sheetRef.current) sheetRef.current.style.transition = 'none';
  }

  function onPointerMove(e: PointerEvent<HTMLElement>) {
    const start = startRef.current;
    if (!start || start.pointerId !== e.pointerId) return;
    const raw = e.clientY - start.y;
    const clamped = raw < 0 ? (expandable && !expanded ? Math.max(-140, raw) : Math.max(-28, raw * 0.25)) : raw;
    if (sheetRef.current) sheetRef.current.style.transform = `translateY(${clamped}px)`;
  }

  function finishDrag(e: PointerEvent<HTMLElement>) {
    const start = startRef.current;
    if (!start || start.pointerId !== e.pointerId) return;
    startRef.current = null;
    const delta = e.clientY - start.y;
    const elapsed = Math.max(1, performance.now() - start.time);
    const velocity = delta / elapsed;
    resetSheetTransform();

    if (expandable && !expanded && (delta < -48 || velocity < -0.45)) {
      setExpanded(true);
      return;
    }
    if (expanded && delta > 48 && delta <= 150 && velocity <= 0.65) {
      setExpanded(false);
      return;
    }
    if (delta > 72 || velocity > 0.45) onClose();
  }

  return {
    expanded,
    sheetRef,
    handleProps: {
      onPointerDown,
      onPointerMove,
      onPointerUp: finishDrag,
      onPointerCancel: finishDrag,
    },
  };
}
