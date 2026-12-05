import { useState } from 'react';
import { BrowserRouter, Route, Routes } from 'react-router-dom';
import type { DashboardId } from './types/api';
import { loadSettings } from './lib/settings';
import { AppShell } from './components/AppShell';
import { HomePage } from './pages/HomePage';
import { LaneGridPage } from './pages/LaneGridPage';
import { DetailsPage } from './pages/DetailsPage';
import { ActorPage } from './pages/ActorPage';
import { SearchPage } from './pages/SearchPage';
import { ListDetailPage } from './pages/ListDetailPage';
import { PlayerPage } from './pages/PlayerPage';
import { LibraryPage } from './pages/LibraryPage';
import { SettingsPage } from './pages/SettingsPage';

export function App() {
  const [dashboardId, setDashboardId] = useState<DashboardId>(() => loadSettings().activeDashboard);

  return (
    <BrowserRouter>
      <Routes>
        <Route path="/play/:mediaType/:id" element={<PlayerPage />} />
        <Route
          path="*"
          element={
            <AppShell activeDashboard={dashboardId} onDashboardChange={setDashboardId}>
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
            </AppShell>
          }
        />
      </Routes>
    </BrowserRouter>
  );
}

export default App;
