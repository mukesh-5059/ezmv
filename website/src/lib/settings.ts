import type { AppSettings, DashboardId, ExternalPlayerId } from '../types';

export const DEFAULT_API_BASE_URL = 'https://backend-revised.mkdummy2025.workers.dev';
const SETTINGS_KEY = 'ezmv_web_settings_v1';

export const MIN_SUBTITLE_FONT_SIZE = 14;
export const MAX_SUBTITLE_FONT_SIZE = 48;
export const DEFAULT_SUBTITLE_FONT_SIZE = 22;

export const DEFAULT_SETTINGS: AppSettings = {
  apiBaseUrl: DEFAULT_API_BASE_URL,
  activeDashboard: 'tamil',
  preferredQuality: 'Auto',
  preferredExternalPlayer: 'auto',
  preferredAudioLangs: ['Tamil', 'English', 'Japanese'],
  preferredSubtitleLang: 'English',
  subtitleFontSize: DEFAULT_SUBTITLE_FONT_SIZE,
  subtitleDelaySeconds: 0,
  hornetEnabled: true,
};

function normalizeSubtitleFontSize(val: unknown): number {
  if (typeof val === 'number' && Number.isFinite(val)) {
    return Math.min(MAX_SUBTITLE_FONT_SIZE, Math.max(MIN_SUBTITLE_FONT_SIZE, Math.round(val)));
  }
  if (val === 'small') return 18;
  if (val === 'large') return 28;
  return DEFAULT_SUBTITLE_FONT_SIZE;
}

let cachedSettings: AppSettings | null = null;
let cachedRawSettings: string | null = null;

export function loadSettings(): AppSettings {
  try {
    const raw = localStorage.getItem(SETTINGS_KEY);
    if (!raw) {
      cachedRawSettings = null;
      cachedSettings = DEFAULT_SETTINGS;
      return DEFAULT_SETTINGS;
    }
    if (cachedSettings && cachedRawSettings === raw) return cachedSettings;
    const parsed = JSON.parse(raw) as Partial<AppSettings>;
    const normalized: AppSettings = {
      apiBaseUrl: normalizeBaseUrl(parsed.apiBaseUrl) || DEFAULT_API_BASE_URL,
      activeDashboard: isDashboardId(parsed.activeDashboard) ? parsed.activeDashboard : 'tamil',
      preferredQuality: parsed.preferredQuality || 'Auto',
      preferredExternalPlayer: isExternalPlayerId(parsed.preferredExternalPlayer) ? parsed.preferredExternalPlayer : 'auto',
      preferredAudioLangs: Array.isArray(parsed.preferredAudioLangs) ? parsed.preferredAudioLangs : DEFAULT_SETTINGS.preferredAudioLangs,
      preferredSubtitleLang: parsed.preferredSubtitleLang || 'English',
      subtitleFontSize: normalizeSubtitleFontSize(parsed.subtitleFontSize),
      subtitleDelaySeconds: typeof parsed.subtitleDelaySeconds === 'number' ? parsed.subtitleDelaySeconds : 0,
      lastEmbedProviderId: typeof parsed.lastEmbedProviderId === 'string' && parsed.lastEmbedProviderId ? parsed.lastEmbedProviderId : undefined,
      hornetEnabled: parsed.hornetEnabled !== false,
    };
    cachedRawSettings = raw;
    cachedSettings = normalized;
    return normalized;
  } catch {
    return DEFAULT_SETTINGS;
  }
}

export function saveSettings(next: Partial<AppSettings>): AppSettings {
  const merged = {
    ...loadSettings(),
    ...next,
  };
  merged.apiBaseUrl = normalizeBaseUrl(merged.apiBaseUrl) || DEFAULT_API_BASE_URL;
  const raw = JSON.stringify(merged);
  localStorage.setItem(SETTINGS_KEY, raw);
  cachedRawSettings = raw;
  cachedSettings = merged;
  return merged;
}

export function resetApiBaseUrl(): AppSettings {
  return saveSettings({ apiBaseUrl: DEFAULT_API_BASE_URL });
}

export function normalizeBaseUrl(url?: string | null): string {
  if (!url) return '';
  return url.trim().replace(/\/+$/, '');
}

function isDashboardId(val: unknown): val is DashboardId {
  return val === 'tamil' || val === 'english' || val === 'anime';
}

function isExternalPlayerId(val: unknown): val is ExternalPlayerId {
  return val === 'auto' || val === 'm3u' || val === 'vlc' || val === 'mpv-handler' || val === 'iina' || val === 'potplayer';
}
