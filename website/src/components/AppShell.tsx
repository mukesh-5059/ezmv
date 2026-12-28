import { useEffect, useRef, useState, type ReactNode } from 'react';
import { NavLink, useLocation, useNavigate } from 'react-router-dom';
import { Bookmark, Film, Home, Search, Settings, Swords } from 'lucide-react';
import type { DashboardId } from '../types';
import { loadSettings, saveSettings } from '../lib/settings';
import { storage } from '../lib/storage';
import { HornetCompanion, useIsDesktopPointer } from './HornetCompanion';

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

const MOBILE_NAV_ITEMS = NAV_ITEMS.slice(0, 3);

interface AppShellProps {
  activeDashboard: DashboardId;
  onDashboardChange: (id: DashboardId) => void;
  children: ReactNode;
}

export function AppShell({ activeDashboard, onDashboardChange, children }: AppShellProps) {
  const navigate = useNavigate();
  const location = useLocation();
  const scrollRef = useRef<HTMLDivElement>(null);
  const [counts, setCounts] = useState({ watching: 0, completed: 0, watchlist: 0 });
  const [hornetEnabled, setHornetEnabled] = useState<boolean>(() => loadSettings().hornetEnabled !== false);
  const isDesktopPointer = useIsDesktopPointer();
  const isHome = location.pathname === '/';

  function toggleHornet() {
    const next = !hornetEnabled;
    saveSettings({ hornetEnabled: next });
    setHornetEnabled(next);
  }

  useEffect(() => {
    if (scrollRef.current) scrollRef.current.scrollTop = 0;
  }, [location.pathname]);

  useEffect(() => {
    let cancelled = false;
    const refresh = () => {
      storage.getLibraryCounts().then((c) => {
        if (!cancelled) setCounts(c);
      });
    };
    refresh();
    const unsub = storage.subscribeLibraryChange(refresh);
    return () => {
      cancelled = true;
      unsub();
    };
  }, []);

  function handleDashboardPick(id: DashboardId) {
    saveSettings({ activeDashboard: id });
    onDashboardChange(id);
    if (location.pathname !== '/') navigate('/');
  }

  const currentDashboard = activeDashboard || loadSettings().activeDashboard;

  return (
    <div className="fixed inset-0 overflow-hidden bg-[#07080B] text-white flex flex-col md:static md:h-auto md:min-h-dvh md:overflow-visible md:flex-row">
      <aside className="hidden md:flex md:w-[72px] lg:w-[220px] md:shrink-0 md:flex-col md:justify-between bg-[#0E1015] border-r border-[#1C1D24] fixed inset-y-0 left-0 z-30 md:px-2.5 lg:px-4 py-6 pt-[max(1.5rem,env(safe-area-inset-top))] pb-[max(1.5rem,env(safe-area-inset-bottom))] pl-[max(0.625rem,env(safe-area-inset-left))] lg:pl-[max(1rem,env(safe-area-inset-left))]">
        <div>
          <button
            type="button"
            onClick={() => navigate('/')}
            aria-label="EzMv Home"
            className="flex items-center justify-center lg:justify-start gap-2.5 lg:px-3 pb-7 text-left w-full cursor-pointer active:scale-[0.97]"
          >
            <span className="flex h-9 w-9 lg:h-8 lg:w-8 items-center justify-center rounded-lg bg-[#E50914] text-white shrink-0">
              <Film className="h-4 w-4" strokeWidth={2.4} />
            </span>
            <span className="hidden lg:inline text-xl font-extrabold tracking-tight text-white">EzMv</span>
          </button>

          <nav aria-label="Primary" className="flex flex-col gap-1.5">
            {NAV_ITEMS.map(({ to, label, icon: Icon, end }) => (
              <NavLink
                key={to}
                to={to}
                end={end}
                title={label}
                aria-label={label}
                data-silk-protect=""
                className={({ isActive }) =>
                  `flex items-center justify-center lg:justify-start gap-3 rounded-lg min-h-[44px] lg:min-h-0 px-2 lg:px-3 py-2.5 text-sm font-medium transition-colors active:scale-[0.98] ${
                    isActive
                      ? 'bg-[#1C1D24] text-white font-semibold'
                      : 'text-[#9E9EA7] hover:bg-[#131418] hover:text-white'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    <Icon className={`h-5 w-5 lg:h-4 lg:w-4 shrink-0 ${isActive ? 'text-[#E50914]' : 'text-[#9E9EA7]'}`} />
                    <span className="hidden lg:inline">{label}</span>
                  </>
                )}
              </NavLink>
            ))}
          </nav>
        </div>

        <div className="space-y-2.5">
          {isDesktopPointer && (
            <button
              type="button"
              onClick={toggleHornet}
              aria-pressed={hornetEnabled}
              title={hornetEnabled ? 'Turn Hornet Off' : 'Turn Hornet On'}
              data-hornet-ignore=""
              data-silk-protect=""
              className={`flex items-center justify-center lg:justify-between gap-2 rounded-xl border w-full min-h-[40px] px-2 lg:px-3.5 py-2 text-xs font-semibold transition-colors cursor-pointer active:scale-[0.98] ${
                hornetEnabled
                  ? 'bg-[#131418] border-[#30323E] text-white hover:border-[#E50914]/60'
                  : 'bg-[#131418]/60 border-[#1C1D24] text-[#9E9EA7] hover:text-white'
              }`}
            >
              <span className="flex items-center gap-2 min-w-0">
                <Swords className={`h-4 w-4 shrink-0 ${hornetEnabled ? 'text-[#E50914]' : 'text-[#6E717E]'}`} />
                <span className="hidden lg:inline truncate">Hornet</span>
              </span>
              <span
                className={`hidden lg:inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-bold ${
                  hornetEnabled ? 'bg-[#E50914]/20 text-[#FF5A5F]' : 'bg-[#1C1D24] text-[#6E717E]'
                }`}
              >
                {hornetEnabled ? 'ON' : 'OFF'}
              </span>
            </button>
          )}

          <div className="hidden lg:block rounded-xl bg-[#131418] border border-[#1C1D24] px-3.5 py-3 text-xs text-[#9E9EA7] tabular-nums">
            <div className="font-semibold text-[#E0E0E6] mb-1">Local Library</div>
            <div>
              {counts.watching} active · {counts.watchlist} saved
            </div>
            <div className="text-[#6E717E] mt-0.5">{counts.completed} watched</div>
          </div>
        </div>
      </aside>

      <HornetCompanion enabled={hornetEnabled} />

      <div
        ref={scrollRef}
        className="flex-1 min-h-0 overflow-y-auto overscroll-y-contain md:overflow-visible md:pl-[72px] lg:pl-[220px] flex flex-col min-w-0"
      >
        {isHome && (
          <header className="sticky top-0 shrink-0 z-20 min-h-[58px] sm:min-h-[68px] pt-[env(safe-area-inset-top)] bg-[#07080B] shadow-[inset_0_-1px_0_#131418] pl-[max(0.75rem,env(safe-area-inset-left))] pr-[max(0.75rem,env(safe-area-inset-right))] sm:px-7 flex items-center gap-2 sm:gap-4">
            <button
              type="button"
              onClick={() => navigate('/')}
              className="flex md:hidden items-center justify-center h-9 w-9 -ml-1 shrink-0 cursor-pointer active:scale-[0.95]"
              aria-label="EzMv Home"
            >
              <span className="flex h-7 w-7 items-center justify-center rounded-md bg-[#E50914] text-white">
                <Film className="h-3.5 w-3.5" strokeWidth={2.4} />
              </span>
            </button>

            <div
              role="tablist"
              aria-label="Catalog Dashboards"
              className="inline-flex items-center rounded-full bg-[#131418] ring-1 ring-inset ring-[#1C1D24] p-1 gap-0.5 sm:gap-1 min-w-0 overflow-x-auto hide-scrollbar"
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
                    className={`min-h-[38px] md:min-h-[36px] px-2.5 sm:px-4 py-1.5 rounded-full text-xs sm:text-sm font-semibold whitespace-nowrap shrink-0 transition-colors cursor-pointer active:scale-[0.97] ${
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

            <button
              type="button"
              onClick={() => navigate('/settings')}
              aria-label="Settings"
              className="md:hidden ml-auto flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-[#131418] border border-[#1C1D24] text-[#E0E0E6] active:scale-[0.95] cursor-pointer"
            >
              <Settings className="h-4 w-4" />
            </button>
          </header>
        )}

        <main className={`flex-1 min-w-0 ${isHome ? '' : 'pt-[env(safe-area-inset-top)]'}`}>{children}</main>
      </div>

      <nav
        aria-label="Mobile Navigation"
        className="md:hidden shrink-0 z-30 ios-safe-pb pl-[env(safe-area-inset-left)] pr-[env(safe-area-inset-right)] bg-[#0E1015] border-t border-[#1C1D24] grid grid-cols-3"
      >
        {MOBILE_NAV_ITEMS.map(({ to, label, icon: Icon, end }) => (
          <NavLink
            key={to}
            to={to}
            end={end}
            aria-label={label}
            className={({ isActive }) =>
              `flex flex-col items-center justify-center gap-0.5 min-h-[50px] py-1.5 text-[11px] font-medium active:scale-[0.95] transition-transform ${
                isActive ? 'text-white' : 'text-[#9E9EA7]'
              }`
            }
          >
            {({ isActive }) => (
              <>
                <span className="relative">
                  <Icon className={`h-[18px] w-[18px] ${isActive ? 'text-[#E50914]' : ''}`} />
                  {to === '/library' && counts.watching > 0 && (
                    <span
                      aria-label="In progress"
                      className="absolute -top-0.5 -right-1.5 h-2 w-2 rounded-full bg-[#E50914] ring-2 ring-[#0E1015]"
                    />
                  )}
                </span>
                <span className="truncate max-w-full px-1">{label.split(' ')[0]}</span>
              </>
            )}
          </NavLink>
        ))}
      </nav>
    </div>
  );
}
