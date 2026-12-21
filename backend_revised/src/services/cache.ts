import { Context } from 'hono';

export function deferCacheWrite(c: Context<any>, work: Promise<unknown>): void {
  try {
    c.executionCtx.waitUntil(work.catch(() => {}));
  } catch {}
}

export class CacheService {
  private cache?: Cache;

  constructor() {
    if (typeof caches !== 'undefined') {
      this.cache = caches.default;
    }
  }

  async get<T>(keyUrl: string): Promise<T | null> {
    if (!this.cache) return null;
    try {
      const cacheKey = new Request(keyUrl);
      const cached = await this.cache.match(cacheKey);
      if (!cached) return null;
      return (await cached.json()) as T;
    } catch (err: any) {
      console.warn(`[Cache MATCH ERROR] ${keyUrl}:`, err.message);
      return null;
    }
  }

  async set(keyUrl: string, data: any, ttlSeconds: number): Promise<void> {
    if (!this.cache) return;
    try {
      const cacheKey = new Request(keyUrl);
      const cacheInit: ResponseInit = {
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': `public, max-age=${ttlSeconds}`,
        },
      };
      await this.cache.put(cacheKey, new Response(JSON.stringify(data), cacheInit));
    } catch (err: any) {
      console.warn(`[Cache PUT ERROR] ${keyUrl}:`, err.message);
    }
  }

  async delete(keyUrl: string): Promise<boolean> {
    if (!this.cache) return false;
    try {
      const cacheKey = new Request(keyUrl);
      return await this.cache.delete(cacheKey);
    } catch (_) {
      return false;
    }
  }
}

