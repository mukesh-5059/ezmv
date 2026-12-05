import leoProfanity from 'leo-profanity';

leoProfanity.loadDictionary('en');

leoProfanity.add([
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
]);

leoProfanity.remove(['snatch', 'bastard', 'bastards', 'hell', 'damn']);

export function isProfane(text?: string | null): boolean {
  if (!text || typeof text !== 'string') return false;
  return leoProfanity.check(text);
}
