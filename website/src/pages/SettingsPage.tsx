import { useRef, useState, type ChangeEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { ArrowLeft, Check, Download, RotateCcw, Trash2, Upload } from 'lucide-react';
import type { AppSettings } from '../types';
import { apiClient } from '../lib/apiClient';
import { DEFAULT_API_BASE_URL, loadSettings, resetApiBaseUrl, saveSettings } from '../lib/settings';
import { ExternalPlayerSelect } from '../components/ExternalPlayerSelect';
import { storage } from '../lib/storage';

export function SettingsPage() {
  const navigate = useNavigate();
  const [settings, setSettings] = useState<AppSettings>(() => loadSettings());
  const [apiInput, setApiInput] = useState(settings.apiBaseUrl);
  const [connStatus, setConnStatus] = useState<{ ok: boolean; message: string } | null>(null);
  const [testing, setTesting] = useState(false);
  const [backupNotice, setBackupNotice] = useState<string | null>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  async function handleSaveServer() {
    const next = saveSettings({ apiBaseUrl: apiInput });
    setSettings(next);
    setApiInput(next.apiBaseUrl);
    await handleTestConnection(next.apiBaseUrl);
  }

  async function handleResetServer() {
    const next = resetApiBaseUrl();
    setSettings(next);
    setApiInput(DEFAULT_API_BASE_URL);
    await handleTestConnection(DEFAULT_API_BASE_URL);
  }

  async function handleTestConnection(target?: string) {
    setTesting(true);
    const res = await apiClient.testConnection(target ?? apiInput);
    setConnStatus(res);
    setTesting(false);
  }

  function updatePref<K extends keyof AppSettings>(key: K, value: AppSettings[K]) {
    const next = saveSettings({ [key]: value });
    setSettings(next);
  }

  async function handleExport() {
    const json = await storage.exportLibraryJson();
    const blob = new Blob([json], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `ezmv-library-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
    setBackupNotice('Library exported.');
  }

  async function handleImport(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      const text = await file.text();
      await storage.importLibraryJson(text);
      setBackupNotice('Library backup restored.');
    } catch (err) {
      setBackupNotice(err instanceof Error ? err.message : 'Invalid backup file.');
    } finally {
      e.target.value = '';
    }
  }

  async function handleClearAll() {
    await storage.clearAllHistory();
    storage.clearSearchHistory();
    setBackupNotice('Watch history and search history cleared.');
  }

  return (
    <div className="px-3.5 sm:px-7 py-4 sm:py-6 max-w-3xl space-y-5 sm:space-y-8">
      <div className="flex items-center gap-3">
        <button
          type="button"
          onClick={() => navigate(-1)}
          aria-label="Back"
          className="md:hidden flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-[#131418] border border-[#1C1D24] text-[#E0E0E6] active:scale-[0.95] cursor-pointer"
        >
          <ArrowLeft className="h-5 w-5" />
        </button>
        <h1 className="text-xl sm:text-2xl font-bold text-white">Settings</h1>
      </div>

      <section className="rounded-2xl bg-[#131418] border border-[#1C1D24] p-4 sm:p-5 space-y-4">
        <h2 className="text-base font-bold text-white">Playback Preferences</h2>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <label className="space-y-1.5 text-sm">
            <span className="block text-xs font-semibold text-[#9E9EA7]">Preferred Stream Quality</span>
            <select
              value={settings.preferredQuality}
              onChange={(e) => updatePref('preferredQuality', e.target.value as AppSettings['preferredQuality'])}
              className="w-full h-11 sm:h-10 rounded-lg bg-[#1C1D24] border border-[#252730] px-3 text-base sm:text-sm text-white"
            >
              <option value="Auto">Auto (Fastest Browser Stream)</option>
              <option value="4K UHD">4K UHD</option>
              <option value="1080p">1080p</option>
              <option value="720p">720p</option>
            </select>
          </label>

          <label className="space-y-1.5 text-sm">
            <span className="block text-xs font-semibold text-[#9E9EA7]">Default Subtitle Language</span>
            <select
              value={settings.preferredSubtitleLang}
              onChange={(e) => updatePref('preferredSubtitleLang', e.target.value)}
              className="w-full h-11 sm:h-10 rounded-lg bg-[#1C1D24] border border-[#252730] px-3 text-base sm:text-sm text-white"
            >
              <option value="English">English</option>
              <option value="Tamil">Tamil</option>
              <option value="Hindi">Hindi</option>
              <option value="Spanish">Spanish</option>
              <option value="All">Off / Manual</option>
            </select>
          </label>

          <label className="space-y-1.5 text-sm sm:col-span-2">
            <span className="block text-xs font-semibold text-[#9E9EA7]">Preferred External Player</span>
            <ExternalPlayerSelect
              value={settings.preferredExternalPlayer}
              onChange={(next) => updatePref('preferredExternalPlayer', next)}
              className="w-full h-11 rounded-xl bg-[#1C1D24] border border-[#252730] px-3.5 text-base sm:text-sm font-medium text-white cursor-pointer"
            />
          </label>

          <label className="sm:col-span-2 flex items-center justify-between gap-4 rounded-xl bg-[#1C1D24] border border-[#252730] px-3.5 py-3 cursor-pointer">
            <div className="min-w-0">
              <div className="text-sm font-semibold text-white">Block Embed Popups</div>
              <div className="text-xs text-[#9E9EA7] mt-0.5">
                Sandboxes embed players by default. Turn off if players refuse sandbox mode.
              </div>
            </div>
            <input
              type="checkbox"
              checked={settings.blockEmbedPopups !== false}
              onChange={(e) => updatePref('blockEmbedPopups', e.target.checked)}
              className="h-4 w-4 accent-[#E50914] shrink-0 cursor-pointer"
            />
          </label>
        </div>
      </section>

      <section className="rounded-2xl bg-[#131418] border border-[#1C1D24] p-4 sm:p-5 space-y-4">
        <h2 className="text-base font-bold text-white">Local Library Backup</h2>
        <p className="text-xs text-[#9E9EA7]">
          All watch progress, watchlist items, and starred lists stay in this browser. Export a JSON file anytime to move
          your library to another browser or device.
        </p>

        <div className="grid grid-cols-2 sm:flex sm:flex-wrap gap-2.5 sm:gap-3">
          <button
            type="button"
            onClick={handleExport}
            className="inline-flex min-h-[42px] sm:min-h-0 justify-center items-center gap-2 rounded-lg bg-[#1C1D24] border border-[#30323E] px-4 py-2 text-xs font-semibold text-white hover:bg-[#252730] active:scale-[0.97] cursor-pointer"
          >
            <Download className="h-3.5 w-3.5" />
            <span>Export JSON</span>
          </button>

          <button
            type="button"
            onClick={() => fileInputRef.current?.click()}
            className="inline-flex min-h-[42px] sm:min-h-0 justify-center items-center gap-2 rounded-lg bg-[#1C1D24] border border-[#30323E] px-4 py-2 text-xs font-semibold text-white hover:bg-[#252730] active:scale-[0.97] cursor-pointer"
          >
            <Upload className="h-3.5 w-3.5" />
            <span>Import JSON</span>
          </button>
          <input ref={fileInputRef} type="file" accept="application/json" onChange={handleImport} className="hidden" />

          <button
            type="button"
            onClick={handleClearAll}
            className="col-span-2 sm:col-span-1 inline-flex min-h-[42px] sm:min-h-0 justify-center items-center gap-2 rounded-lg bg-[#1C1D24] border border-[#30323E] px-4 py-2 text-xs font-semibold text-[#E0E0E6] hover:text-white active:scale-[0.97] cursor-pointer"
          >
            <Trash2 className="h-3.5 w-3.5 text-[#E50914]" />
            <span>Clear History</span>
          </button>
        </div>

        {backupNotice && (
          <div className="inline-flex items-center gap-1.5 text-xs text-emerald-400">
            <Check className="h-3.5 w-3.5" />
            <span>{backupNotice}</span>
          </div>
        )}
      </section>

      <section className="rounded-2xl bg-[#131418] border border-[#1C1D24] p-4 sm:p-5 space-y-4">
        <h2 className="text-base font-bold text-white">Server Endpoint</h2>
        <div className="grid grid-cols-2 sm:flex gap-2.5">
          <input
            type="url"
            value={apiInput}
            onChange={(e) => setApiInput(e.target.value)}
            aria-label="Backend API URL"
            className="col-span-2 sm:flex-1 h-11 sm:h-10 rounded-lg bg-[#1C1D24] border border-[#252730] px-3 text-base sm:text-sm text-white"
          />
          <button
            type="button"
            onClick={handleSaveServer}
            disabled={testing}
            className="h-11 sm:h-10 px-4 rounded-lg bg-[#E50914] text-xs font-bold text-white hover:bg-[#FF3B30] active:scale-[0.98] cursor-pointer"
          >
            {testing ? 'Testing…' : 'Save & Test'}
          </button>
          <button
            type="button"
            onClick={handleResetServer}
            className="inline-flex items-center justify-center gap-1.5 h-11 sm:h-10 px-3 rounded-lg bg-[#1C1D24] border border-[#30323E] text-xs font-semibold text-[#E0E0E6] hover:text-white active:scale-[0.98] cursor-pointer"
          >
            <RotateCcw className="h-3.5 w-3.5" />
            <span>Reset</span>
          </button>
        </div>

        {connStatus && (
          <div className={`text-xs font-medium ${connStatus.ok ? 'text-emerald-400' : 'text-[#FF3B30]'}`}>
            {connStatus.message}
          </div>
        )}
      </section>
    </div>
  );
}
