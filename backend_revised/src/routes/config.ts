import { Hono } from 'hono';
import { Bindings, Variables } from '../types';
import { ConfigService } from '../services/config';

export const configRouter = new Hono<{ Bindings: Bindings; Variables: Variables }>();

configRouter.get('/domains', async (c) => {
  const refresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';
  const config = new ConfigService(c.env.CONFIG_KV);
  const [embed_providers, source_domains] = await Promise.all([
    config.getEmbedProviders(refresh),
    config.getSourceDomains(refresh),
  ]);
  c.header('Cache-Control', refresh ? 'no-store' : 'public, max-age=300, stale-while-revalidate=60');
  return c.json({ embed_providers, source_domains });
});

configRouter.get('/domains/sources', async (c) => {
  const refresh = c.req.query('refresh') === 'true' || c.req.query('cache') === 'false';
  const config = new ConfigService(c.env.CONFIG_KV);
  const sourceDomains = await config.getSourceDomains(refresh);
  c.header('Cache-Control', refresh ? 'no-store' : 'public, max-age=300, stale-while-revalidate=60');
  return c.json(sourceDomains);
});
