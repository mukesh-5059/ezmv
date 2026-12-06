import fs from 'node:fs';
import path from 'node:path';
import defaultDomains from '../src/config/domains.json';

interface EmbedProvider {
  id: string;
  provider: string;
  tier: 'core' | 'extras';
  bias?: 'global' | 'asian-friendly' | 'anime';
  description?: string;
  movieTemplate: string;
  tvTemplate: string;
  sandboxCompatible: boolean;
}

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
const EMBED_TRACKER_URL = 'https://raw.githubusercontent.com/Astralchemist/tmdb-embed-providers/main/src/providers.ts';
const PHISHER_DOMAINS_URL = 'https://raw.githubusercontent.com/phisher98/TVVVV/refs/heads/main/domains.json';

async function fetchText(url: string, timeoutMs = 10000): Promise<string | null> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, { signal: controller.signal, headers: { 'User-Agent': UA } });
    return res.ok ? await res.text() : null;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

function toUrlTemplate(raw: string): string {
  return raw
    .replace(/\$\{n\(id\)\}|\$\{id\}/g, '{id}')
    .replace(/\$\{s\}/g, '{s}')
    .replace(/\$\{e\}/g, '{e}');
}

function parseEmbedTracker(source: string): EmbedProvider[] {
  const providers: EmbedProvider[] = [];
  const blockRe = /\{\s*\n\s*id:\s*['"]([^'"]+)['"][\s\S]*?\n\s*\},/g;
  const seen = new Set<string>();

  for (const match of source.matchAll(blockRe)) {
    const block = match[0];
    const id = match[1].trim();
    if (!id || seen.has(id)) continue;

    const labelMatch = block.match(/\blabel:\s*['"]([^'"]+)['"]/);
    const tierMatch = block.match(/\btier:\s*['"](core|extras)['"]/);
    const biasMatch = block.match(/\bbias:\s*['"](global|asian-friendly|anime)['"]/);
    const movieMatch = block.match(/\bbuildMovieUrl:\s*\([^)]*\)\s*=>\s*`([^`]+)`/);
    const tvMatch = block.match(/\bbuildTvUrl:\s*\([^)]*\)\s*=>\s*`([^`]+)`/);
    if (!labelMatch || !movieMatch || !tvMatch) continue;

    const notesMatch = block.match(/\bnotes:\s*(['"])((?:\\.|(?!\1).)*)\1/);
    const description = notesMatch ? notesMatch[2].replace(/\\'/g, "'").trim() : '';

    seen.add(id);
    providers.push({
      id,
      provider: labelMatch[1].trim(),
      tier: tierMatch?.[1] === 'extras' ? 'extras' : 'core',
      bias: (biasMatch?.[1] as EmbedProvider['bias']) || 'global',
      description,
      movieTemplate: toUrlTemplate(movieMatch[1]),
      tvTemplate: toUrlTemplate(tvMatch[1]),
      sandboxCompatible: !/sandbox/i.test(description),
    });
  }

  return providers;
}

async function resolveEmbedProviders(): Promise<EmbedProvider[]> {
  const raw = await fetchText(EMBED_TRACKER_URL);
  if (raw) {
    const parsed = parseEmbedTracker(raw);
    if (parsed.length > 0) {
      console.log(`[embeds] Parsed ${parsed.length} providers from Astralchemist/tmdb-embed-providers`);
      return parsed;
    }
  }
  console.warn('[embeds] Using fallback embed providers.');
  return defaultDomains.embed_providers as EmbedProvider[];
}

async function resolveSourceDomains(): Promise<Record<string, string>> {
  const raw = await fetchText(PHISHER_DOMAINS_URL);
  if (raw) {
    try {
      const parsed = JSON.parse(raw) as Record<string, unknown>;
      const domains: Record<string, string> = {};
      for (const [k, v] of Object.entries(parsed)) {
        if (typeof v === 'string' && /^https?:\/\//i.test(v)) domains[k] = v.trim().replace(/\/+$/, '');
      }
      if (Object.keys(domains).length > 0) {
        console.log(`[domains] Loaded ${Object.keys(domains).length} domains from phisher98/TVVVV`);
        return domains;
      }
    } catch (err) {
      console.warn('[domains] Failed to parse phisher98/TVVVV JSON:', err);
    }
  }
  console.warn('[domains] Using fallback source domains.');
  return defaultDomains.source_domains as Record<string, string>;
}

async function main() {
  const outFlagIdx = process.argv.indexOf('--out-dir');
  const outDir = outFlagIdx !== -1 && process.argv[outFlagIdx + 1] ? process.argv[outFlagIdx + 1] : '.domains-out';

  const [embedProviders, sourceDomains] = await Promise.all([resolveEmbedProviders(), resolveSourceDomains()]);

  fs.mkdirSync(outDir, { recursive: true });
  fs.writeFileSync(path.join(outDir, 'embed_providers.json'), JSON.stringify(embedProviders, null, 2));
  fs.writeFileSync(path.join(outDir, 'source_domains.json'), JSON.stringify(sourceDomains, null, 2));
  console.log(`Wrote ${embedProviders.length} embed providers and ${Object.keys(sourceDomains).length} source domains to ${outDir}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
