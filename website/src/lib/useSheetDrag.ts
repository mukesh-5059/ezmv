import { useEffect, useRef, useState, type PointerEvent } from 'react';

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
  const [dragY, setDragY] = useState<number | null>(null);
  const startRef = useRef<{ y: number; time: number; pointerId: number } | null>(null);

  useEffect(() => {
    if (!isOpen) {
      setExpanded(false);
      setDragY(null);
      startRef.current = null;
    }
  }, [isOpen]);

  function onPointerDown(e: PointerEvent<HTMLElement>) {
    if (mobileOnlyBelowSm && window.innerWidth >= 640) return;
    if ((e.target as HTMLElement).closest('button, a, input, select')) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    startRef.current = { y: e.clientY, time: performance.now(), pointerId: e.pointerId };
    setDragY(0);
  }

  function onPointerMove(e: PointerEvent<HTMLElement>) {
    const start = startRef.current;
    if (!start || start.pointerId !== e.pointerId) return;
    const raw = e.clientY - start.y;
    const clamped = raw < 0 ? (expandable && !expanded ? Math.max(-140, raw) : Math.max(-28, raw * 0.25)) : raw;
    setDragY(clamped);
  }

  function finishDrag(e: PointerEvent<HTMLElement>) {
    const start = startRef.current;
    if (!start || start.pointerId !== e.pointerId) return;
    startRef.current = null;
    const delta = e.clientY - start.y;
    const elapsed = Math.max(1, performance.now() - start.time);
    const velocity = delta / elapsed;
    setDragY(null);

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
    dragY,
    dragging: dragY !== null,
    handleProps: {
      onPointerDown,
      onPointerMove,
      onPointerUp: finishDrag,
      onPointerCancel: finishDrag,
    },
  };
}
