import { useEffect, useState } from 'react';

interface HornetHitDetail {
  x: number;
  y: number;
  radius: number;
  dx: number;
  dy: number;
  impact?: (kind?: string, count?: number) => void;
  contact?: (rect: DOMRect) => { x: number; y: number } | null;
  bounce?: (point: { x: number; y: number }) => void;
}

interface HornetElement extends HTMLElement {
  size?: number;
  player?: {
    y?: number;
    cast?: { kind?: string; ceiling?: number; distant?: boolean } | null;
  };
}

const DESKTOP_QUERY = '(min-width: 768px) and (any-pointer: fine)';
const INTERACTIVE_SELECTOR = 'button:not(:disabled), a[href], [role="tab"], [role="button"]';
let hornetScriptPromise: Promise<void> | null = null;

function loadHornetScript(): Promise<void> {
  if (customElements.get('hornet-character')) return Promise.resolve();
  if (hornetScriptPromise) return hornetScriptPromise;

  hornetScriptPromise = new Promise((resolve, reject) => {
    const existing = document.querySelector<HTMLScriptElement>('script[data-hornet-bundle="true"]');
    if (existing) {
      existing.addEventListener('load', () => resolve(), { once: true });
      existing.addEventListener('error', () => reject(new Error('Failed to load hornet.js')), { once: true });
      return;
    }
    const script = document.createElement('script');
    script.src = '/hornet.js';
    script.async = true;
    script.dataset.hornetBundle = 'true';
    script.onload = () => resolve();
    script.onerror = () => {
      hornetScriptPromise = null;
      reject(new Error('Failed to load hornet.js'));
    };
    document.body.appendChild(script);
  });

  return hornetScriptPromise;
}

function overlapsHit(r: DOMRect, hit: HornetHitDetail): boolean {
  if (r.width <= 0 || r.height <= 0) return false;
  if (hit.dy === 1 && hit.contact) return Boolean(hit.contact(r));
  const dx = Math.max(0, r.left - hit.x, hit.x - r.right);
  const dy = Math.max(0, r.top - hit.y, hit.y - r.bottom);
  return dx * dx + dy * dy <= hit.radius * hit.radius;
}

export function useIsDesktopPointer(): boolean {
  const [matches, setMatches] = useState(() =>
    typeof window !== 'undefined' ? window.matchMedia(DESKTOP_QUERY).matches : false,
  );

  useEffect(() => {
    const mq = window.matchMedia(DESKTOP_QUERY);
    const update = () => setMatches(mq.matches);
    update();
    mq.addEventListener('change', update);
    return () => mq.removeEventListener('change', update);
  }, []);

  return matches;
}

export function HornetCompanion({ enabled }: { enabled: boolean }) {
  const isDesktop = useIsDesktopPointer();

  useEffect(() => {
    if (!enabled || !isDesktop) return;

    let disposed = false;
    let mountedEl: HornetElement | null = null;
    let swingConsumed = false;
    let lastClickAt = 0;

    const onAction = (event: Event) => {
      const action = (event as CustomEvent<{ action?: string }>).detail?.action;
      if (action === 'attack' || action === 'clawline' || action === 'pogo') {
        swingConsumed = false;
      }
      if (action !== 'soar' || !mountedEl) return;
      const cast = mountedEl.player?.cast;
      if (cast?.kind === 'soar') {
        cast.ceiling = 0;
        if (typeof mountedEl.player?.y === 'number') {
          cast.distant = mountedEl.player.y - 49.5 > 480;
        }
      }
    };

    const onStrike = (event: Event) => {
      const hit = (event as CustomEvent<HornetHitDetail>).detail;
      if (!hit) return;

      const now = performance.now();
      const candidates = document.querySelectorAll<HTMLElement>(INTERACTIVE_SELECTOR);
      let bestEl: HTMLElement | null = null;
      let bestRect: DOMRect | null = null;
      let bestDist = Infinity;

      for (const el of candidates) {
        if (el.closest('[data-hornet-ignore], hornet-character')) continue;
        if (el.getAttribute('aria-disabled') === 'true') continue;
        const rect = el.getBoundingClientRect();
        if (rect.bottom < 0 || rect.top > window.innerHeight || rect.right < 0 || rect.left > window.innerWidth) {
          continue;
        }
        if (!overlapsHit(rect, hit)) continue;

        const cx = Math.min(Math.max(hit.x, rect.left), rect.right);
        const cy = Math.min(Math.max(hit.y, rect.top), rect.bottom);
        const dist = Math.hypot(cx - hit.x, cy - hit.y);
        if (dist < bestDist) {
          bestDist = dist;
          bestEl = el;
          bestRect = rect;
        }
      }

      if (!bestEl || !bestRect) return;
      if (hit.dy === 1) {
        const contactPt = hit.contact?.(bestRect);
        if (contactPt) hit.bounce?.(contactPt);
      }

      if (swingConsumed || now - lastClickAt < 350) return;
      swingConsumed = true;
      lastClickAt = now;
      hit.impact?.('break');
      bestEl.click();
    };

    loadHornetScript()
      .then(() => {
        if (disposed) return;
        const existing = document.querySelector<HornetElement>('hornet-character');
        if (existing) {
          mountedEl = existing;
          existing.addEventListener('silk-strike', onStrike);
          existing.addEventListener('silk-action', onAction);
          return;
        }
        const el = document.createElement('hornet-character') as HornetElement;
        el.setAttribute('data-hornet-bookmark', '');
        el.size = 0.8;
        el.setAttribute('playground', 'body');
        el.addEventListener('silk-strike', onStrike);
        el.addEventListener('silk-action', onAction);
        document.body.appendChild(el);
        mountedEl = el;
      })
      .catch(() => {});

    return () => {
      disposed = true;
      if (mountedEl) {
        mountedEl.removeEventListener('silk-strike', onStrike);
        mountedEl.removeEventListener('silk-action', onAction);
        mountedEl.remove();
        mountedEl = null;
      }
    };
  }, [enabled, isDesktop]);

  return null;
}
