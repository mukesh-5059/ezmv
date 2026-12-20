import { Suspense, lazy, useCallback, useEffect, useState } from 'react';
import { BrowserRouter, Route, Routes } from 'react-router-dom';
import { Loader2 } from 'lucide-react';
import type { DashboardId } from './types';
import { initializeDatabase, type MigrationProgress } from './lib/migrations';
import { loadSettings } from './lib/settings';
import { AppShell } from './components/AppShell';
import { HomePage } from './pages/HomePage';

const LaneGridPage = lazy(() => import('./pages/LaneGridPage').then((m) => ({ default: m.LaneGridPage })));
const DetailsPage = lazy(() => import('./pages/DetailsPage').then((m) => ({ default: m.DetailsPage })));
const ActorPage = lazy(() => import('./pages/ActorPage').then((m) => ({ default: m.ActorPage })));
const SearchPage = lazy(() => import('./pages/SearchPage').then((m) => ({ default: m.SearchPage })));
const ListDetailPage = lazy(() => import('./pages/ListDetailPage').then((m) => ({ default: m.ListDetailPage })));
const PlayerPage = lazy(() => import('./pages/PlayerPage').then((m) => ({ default: m.PlayerPage })));
const LibraryPage = lazy(() => import('./pages/LibraryPage').then((m) => ({ default: m.LibraryPage })));
const SettingsPage = lazy(() => import('./pages/SettingsPage').then((m) => ({ default: m.SettingsPage })));

function RouteFallback() {
  return (
    <div className="min-h-[60dvh] flex items-center justify-center">
      <Loader2 className="h-6 w-6 animate-spin text-[#E50914]" />
    </div>
  );
}

export function App() {
  const [dashboardId, setDashboardId] = useState<DashboardId>(() => loadSettings().activeDashboard);
  const [migration, setMigration] = useState<MigrationProgress | null>(null);

  const runInit = useCallback(() => {
    setMigration(null);
    initializeDatabase((info) => setMigration(info))
      .then(() => {
        setMigration(null);
      })
      .catch((err) => {
        setMigration((prev) => ({
          fromVersion: prev?.fromVersion ?? 1,
          toVersion: prev?.toVersion ?? 2,
          error: err instanceof Error ? err.message : 'Unable to update local library storage.',
        }));
      });
  }, []);

  useEffect(() => {
    runInit();
  }, [runInit]);

  if (migration) {
    return (
      <div className="min-h-dvh bg-[#07080B] text-white flex items-center justify-center p-6 pt-[max(1.5rem,env(safe-area-inset-top))] pb-[max(1.5rem,env(safe-area-inset-bottom))]">
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="migration-title"
          className="w-full max-w-md rounded-2xl bg-[#131418] border border-[#252730] p-6 space-y-4"
        >
          <div className="flex items-center gap-3">
            {!migration.error && <Loader2 className="h-5 w-5 animate-spin text-[#E50914] shrink-0" />}
            <h1 id="migration-title" className="text-base font-bold text-white">
              {migration.error ? 'Library Update Failed' : 'Updating Your Local Library'}
            </h1>
          </div>
          <p className="text-sm text-[#9E9EA7]">
            {migration.error
              ? migration.error
              : `Migrating saved watch progress and watchlist from v${migration.fromVersion} to v${migration.toVersion}.`}
          </p>
          {migration.error && (
            <button
              type="button"
              onClick={runInit}
              className="inline-flex min-h-[44px] items-center justify-center rounded-xl bg-[#E50914] hover:bg-[#FF3B30] active:scale-[0.98] px-5 py-2 text-sm font-semibold text-white cursor-pointer"
            >
              Retry
            </button>
          )}
        </div>
      </div>
    );
  }

  return (
    <BrowserRouter>
      <Suspense fallback={<RouteFallback />}>
        <Routes>
          <Route path="/play/:mediaType/:id" element={<PlayerPage />} />
          <Route
            path="*"
            element={
              <AppShell activeDashboard={dashboardId} onDashboardChange={setDashboardId}>
                <Suspense fallback={<RouteFallback />}>
                  <Routes>
                    <Route path="/" element={<HomePage dashboardId={dashboardId} />} />
                    <Route path="/lane/:dashboardId/:laneId" element={<LaneGridPage />} />
                    <Route path="/details/:mediaType/:tmdbId" element={<DetailsPage />} />
                    <Route path="/actor/:tmdbId" element={<ActorPage />} />
                    <Route path="/search" element={<SearchPage />} />
                    <Route path="/list/:listId" element={<ListDetailPage />} />
                    <Route path="/library" element={<LibraryPage />} />
                    <Route path="/settings" element={<SettingsPage />} />
                  </Routes>
                </Suspense>
              </AppShell>
            }
          />
        </Routes>
      </Suspense>
    </BrowserRouter>
  );
}

export default App;
