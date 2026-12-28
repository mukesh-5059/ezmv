import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { defineConfig, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';

function localDomainsPlugin(): Plugin {
  const rootDir = dirname(fileURLToPath(import.meta.url));
  const sourcesDir = resolve(rootDir, '../../ezmvSources');

  return {
    name: 'local-domains-config',
    configureServer(server) {
      server.middlewares.use('/__local-domains.json', (_req, res) => {
        try {
          const embed_providers = JSON.parse(readFileSync(resolve(sourcesDir, 'embed_providers.json'), 'utf8'));
          const source_domains = JSON.parse(readFileSync(resolve(sourcesDir, 'source_domains.json'), 'utf8'));
          res.setHeader('Content-Type', 'application/json');
          res.setHeader('Cache-Control', 'no-store');
          res.end(JSON.stringify({ embed_providers, source_domains }));
        } catch (err) {
          res.statusCode = 500;
          res.setHeader('Content-Type', 'application/json');
          res.end(JSON.stringify({ error: err instanceof Error ? err.message : String(err) }));
        }
      });
    },
  };
}

export default defineConfig({
  plugins: [react(), tailwindcss(), localDomainsPlugin()],
});
