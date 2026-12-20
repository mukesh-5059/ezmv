const EXTRA_TERMS = [
  'onlyfans',
  'xxx',
  'nsfw',
  'hentai',
  'erotic',
  'erotica',
  'porn',
  'porno',
  'softcore',
  'hardcore',
  'uncensored',
  'threesome',
  'foursome',
  'orgy',
  'milf',
  'jav',
];

const FALLBACK_RE = new RegExp(`\\b(${EXTRA_TERMS.join('|')}|fuck|shit|bitch|cunt|cock|dick|pussy)\\b`, 'i');

interface ProfanityEngine {
  check(text: string): boolean;
}

let loadedEngine: ProfanityEngine | null = null;
let loadPromise: Promise<ProfanityEngine | null> | null = null;

export function warmupProfanity(): Promise<ProfanityEngine | null> {
  if (loadedEngine) return Promise.resolve(loadedEngine);
  if (!loadPromise) {
    loadPromise = import('leo-profanity')
      .then((mod) => {
        const engine = mod.default;
        engine.loadDictionary('en');
        engine.add(EXTRA_TERMS);
        engine.remove(['snatch', 'bastard', 'bastards', 'hell', 'damn']);
        loadedEngine = engine;
        return engine;
      })
      .catch(() => null);
  }
  return loadPromise;
}

export function isProfane(text?: string | null): boolean {
  if (!text || typeof text !== 'string') return false;
  if (loadedEngine) return loadedEngine.check(text);
  void warmupProfanity();
  return FALLBACK_RE.test(text);
}
