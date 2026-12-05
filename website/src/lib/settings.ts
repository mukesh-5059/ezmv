import type { AppSettings, DashboardId } from '../types/api';

export const DEFAULT_API_BASE_URL = 'https://backend-revised.mkdummy2025.workers.dev';
const SETTINGS_KEY = 'ezmv_web_settings_v1';

export const DEFAULT_SETTINGS: AppSettings = {
  apiBaseUrl: DEFAULT_API_BASE_URL,
  activeDashboard: 'tamil',
  preferredQuality: 'Auto',
  preferredAudioLangs: ['Tamil', 'English', 'Japanese'],
  preferredSubtitleLang: 'English',
  subtitleFontSize: 'medium',
  subtitleDelaySeconds: 0,
};

export function loadSettings(): AppSettings {
  try {
    const raw = localStorage.getItem(SETTINGS_KEY);
    if (!raw) return { ...DEFAULT_SETTINGS };
    const parsed = JSON.parse(raw) as Partial<AppSettings>;
    return {
      apiBaseUrl: normalizeBaseUrl(parsed.apiBaseUrl) || DEFAULT_API_BASE_URL,
      activeDashboard: isDashboardId(parsed.activeDashboard) ? parsed.activeDashboard : 'tamil',
      preferredQuality: parsed.preferredQuality || 'Auto',
      preferredAudioLangs: Array.isArray(parsed.preferredAudioLangs) ? parsed.preferredAudioLangs : DEFAULT_SETTINGS.preferredAudioLangs,
      preferredSubtitleLang: parsed.preferredSubtitleLang || 'English',
      subtitleFontSize: parsed.subtitleFontSize || 'medium',
      subtitleDelaySeconds: typeof parsed.subtitleDelaySeconds === 'number' ? parsed.subtitleDelaySeconds : 0,
    };
  } catch {
    return { ...DEFAULT_SETTINGS };
  }
}

export function saveSettings(next: Partial<AppSettings>): AppSettings {
  const merged = {
    ...loadSettings(),
    ...next,
  };
  merged.apiBaseUrl = normalizeBaseUrl(merged.apiBaseUrl) || DEFAULT_API_BASE_URL;
  localStorage.setItem(SETTINGS_KEY, JSON.stringify(merged));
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
