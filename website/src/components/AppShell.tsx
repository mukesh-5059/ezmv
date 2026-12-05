import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { NavLink, useLocation, useNavigate } from 'react-router-dom';
import { Bookmark, Film, Home, Search, Settings } from 'lucide-react';
import type { DashboardId } from '../types/api';
import { loadSettings, saveSettings } from '../lib/settings';
import { storage } from '../lib/storage';

const DASHBOARDS: { id: DashboardId; label: string }[] = [
  { id: 'tamil', label: 'Tamil' },
  { id: 'english', label: 'English' },
  { id: 'anime', label: 'Anime' },
];

const NAV_ITEMS = [
  { to: '/', label: 'Home', icon: Home, end: true },
  { to: '/search', label: 'Search & Lists', icon: Search, end: false },
  { to: '/library', label: 'Library', icon: Bookmark, end: false },
  { to: '/settings', label: 'Settings', icon: Settings, end: false },
];

interface AppShellProps {
  activeDashboard: DashboardId;
  onDashboardChange: (id: DashboardId) => void;
  children: ReactNode;
}

export function AppShell({ activeDashboard, onDashboardChange, children }: AppShellProps) {
  const navigate = useNavigate();
  const location = useLocation();
  const [searchInput, setSearchInput] = useState('');
  const [counts, setCounts] = useState({ watching: 0, completed: 0, watchlist: 0 });

  useEffect(() => {
    let cancelled = false;
    storage.getLibraryCounts().then((c) => {
      if (!cancelled) setCounts(c);
    });
    return () => {
      cancelled = true;
    };
  }, [location.pathname]);

  function handleDashboardPick(id: DashboardId) {
    saveSettings({ activeDashboard: id });
    onDashboardChange(id);
    if (location.pathname !== '/') navigate('/');
  }

  function handleSearchSubmit(e: FormEvent) {
    e.preventDefault();
    const q = searchInput.trim();
    if (!q) {
      navigate('/search');
      return;
    }
    storage.addSearchHistory(q);
    navigate(`/search?q=${encodeURIComponent(q)}`);
  }

  const currentDashboard = activeDashboard || loadSettings().activeDashboard;

  return (
    <div className="min-h-screen bg-[#07080B] text-white flex flex-col lg:flex-row">
      <aside className="hidden lg:flex lg:w-[220px] lg:shrink-0 lg:flex-col lg:justify-between bg-[#0E1015] border-r border-[#1C1D24] fixed inset-y-0 left-0 z-30 px-4 py-6">
        <div>
          <button
            type="button"
            onClick={() => navigate('/')}
            className="flex items-center gap-2.5 px-3 pb-7 text-left cursor-pointer"
          >
            <span className="flex h-8 w-8 items-center justify-center rounded-lg bg-[#E50914] text-white">
              <Film className="h-4 w-4" strokeWidth={2.4} />
            </span>
            <span className="text-xl font-extrabold tracking-tight text-white">EzMv</span>
          </button>

          <nav aria-label="Primary" className="flex flex-col gap-1.5">
            {NAV_ITEMS.map(({ to, label, icon: Icon, end }) => (
              <NavLink
                key={to}
                to={to}
                end={end}
                className={({ isActive }) =>
                  `flex items-center gap-3 rounded-lg px-3 py-2.5 text-sm font-medium transition-colors ${
                    isActive
                      ? 'bg-[#1C1D24] text-white font-semibold'
                      : 'text-[#9E9EA7] hover:bg-[#131418] hover:text-white'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    <Icon className={`h-4 w-4 shrink-0 ${isActive ? 'text-[#E50914]' : 'text-[#9E9EA7]'}`} />
                    <span>{label}</span>
                  </>
                )}
              </NavLink>
            ))}
          </nav>
        </div>

        <div className="rounded-xl bg-[#131418] border border-[#1C1D24] px-3.5 py-3 text-xs text-[#9E9EA7] tabular-nums">
          <div className="font-semibold text-[#E0E0E6] mb-1">Local Library</div>
          <div>
            {counts.watching} active · {counts.watchlist} saved
          </div>
          <div className="text-[#6E717E] mt-0.5">{counts.completed} watched</div>
        </div>
      </aside>

      <div className="flex-1 lg:pl-[220px] flex flex-col min-w-0 pb-20 lg:pb-0">
        <header className="sticky top-0 z-20 h-[68px] bg-[#07080B]/95 backdrop-blur-sm border-b border-[#131418] px-4 sm:px-7 flex items-center justify-between gap-4">
          <div className="flex items-center gap-3 min-w-0">
            <button
              type="button"
              onClick={() => navigate('/')}
              className="flex lg:hidden items-center gap-2 shrink-0 cursor-pointer"
              aria-label="EzMv Home"
            >
              <span className="flex h-7 w-7 items-center justify-center rounded-md bg-[#E50914] text-white">
                <Film className="h-3.5 w-3.5" strokeWidth={2.4} />
              </span>
            </button>

            <div
              role="tablist"
              aria-label="Catalog Dashboards"
              className="inline-flex items-center rounded-full bg-[#131418] border border-[#1C1D24] p-1 gap-1"
            >
              {DASHBOARDS.map((dash) => {
                const active = currentDashboard === dash.id;
                return (
                  <button
                    key={dash.id}
                    type="button"
                    role="tab"
                    aria-selected={active}
                    onClick={() => handleDashboardPick(dash.id)}
                    className={`px-3.5 sm:px-4 py-1.5 rounded-full text-xs sm:text-sm font-semibold transition-colors cursor-pointer ${
                      active
                        ? 'bg-[#E50914] text-white'
                        : 'text-[#9E9EA7] hover:text-white'
                    }`}
                  >
                    {dash.label}
                  </button>
                );
              })}
            </div>
          </div>

          <form onSubmit={handleSearchSubmit} className="hidden sm:flex items-center relative w-64 md:w-72 shrink-0">
            <Search className="h-4 w-4 text-[#6E717E] absolute left-3 pointer-events-none" />
            <input
              type="search"
              value={searchInput}
              onChange={(e) => setSearchInput(e.target.value)}
              placeholder="Search titles or lists…"
              aria-label="Search movies, shows, or lists"
              className="w-full h-9 rounded-lg bg-[#131418] border border-[#252730] pl-9 pr-3 text-sm text-white placeholder-[#6E717E] focus:border-[#30323E] focus:outline-none"
            />
          </form>
        </header>

        <main className="flex-1 min-w-0">{children}</main>
      </div>

      <nav
        aria-label="Mobile Navigation"
        className="lg:hidden fixed bottom-0 inset-x-0 z-30 h-16 bg-[#0E1015]/95 backdrop-blur-sm border-t border-[#1C1D24] grid grid-cols-4"
      >
        {NAV_ITEMS.map(({ to, label, icon: Icon, end }) => (
          <NavLink
            key={to}
            to={to}
            end={end}
            className={({ isActive }) =>
              `flex flex-col items-center justify-center gap-1 text-[11px] font-medium ${
                isActive ? 'text-white' : 'text-[#9E9EA7]'
              }`
            }
          >
            {({ isActive }) => (
              <>
                <Icon className={`h-4 w-4 ${isActive ? 'text-[#E50914]' : ''}`} />
                <span className="truncate max-w-full px-1">{label.split(' ')[0]}</span>
              </>
            )}
          </NavLink>
        ))}
      </nav>
    </div>
  );
}
