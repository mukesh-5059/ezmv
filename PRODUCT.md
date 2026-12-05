# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

`website/`: Vite + React + TypeScript SPA, Tailwind CSS, `@videojs/react` (`10.8.0`) + `hls.js` (`1.7.4`), browser-local `IndexedDB` + `localStorage`. (Sibling clients `mobile_app/` and `tv_app/` are Flutter/Dart sharing `backend_revised`.)

## Users

Friends and family (non-technical viewers) browsing and watching movies, TV series, and anime from desktop or mobile browsers without needing accounts, configuration, or knowledge of scrapers, codecs, or stream links.

## Product Purpose

EzMv is an account-free web streaming client that lets non-technical viewers discover titles, pick up where they left off, and play movies, series episodes, and anime in one click—automatically picking the fastest browser-playable stream while quietly keeping manual stream switching, subtitles, and external-player fallbacks available when needed.

## Positioning

Combines curated multi-region catalogs (`Tamil`, `English`, `Anime`), Bayesian multi-source ratings, client-side Trakt Curated Lists, and automated two-stage stream health/speed ranking (`StreamRanker`) over `backend_revised` with zero user accounts, zero server-side tracking, and zero paid media proxy infrastructure.

## Operating Context

- Viewers land directly on the Home dashboard (`Tamil` / `English` / `Anime`) with zero onboarding wall.
- Runs entirely in the browser against the public Cloudflare Workers backend (`backend-revised.mkdummy2025.workers.dev`), direct client-side `api.trakt.tv` requests (CORS-enabled without custom `User-Agent`), and `opensubtitles-v3.strem.io` / `subs5.strem.io` (`Access-Control-Allow-Origin: *` `.srt` converted client-side to WebVTT).
- No media proxy server is used (free-tier hosting constraint): streams requiring forbidden browser headers (`Referer`, `Origin`, `User-Agent`) or `.mkv` containers on unsupported browsers fall back to a clear "Open in External Player / Copy Link" option rather than silently failing.

## Capabilities and Constraints

- **Home & Catalog**: Dashboard switcher (`Tamil`, `English`, `Anime`), Hero billboard carousel, local Continue Watching lane, horizontal content lanes with paginated `See All` grid, and curated Actors lane (`Tamil`).
- **Auto Stream Picker + Manual Switcher**: Employs `tv_app`'s ranking & probing pattern (browser-compatibility & CORS/range health check + speed/headroom ranking) on Play so non-technical users get immediate playback, while exposing a manual stream switcher (`quality`, `provider`, `size`) and External Player / Copy URL fallback.
- **Player & Subtitles**: `@videojs/react` + `hls.js` + native `<video>`, 5-second watch-progress persistence, resume from saved position, next-episode progression, and client-side OpenSubtitles `.srt` → WebVTT loading with timing delay and font-size controls.
- **Search & Trakt Lists**: Unified search across catalog (`backend_revised` `/api/v1/search` with media type, genre, year, rating filters) and client-side Trakt Curated Lists (`api.trakt.tv` resolved via `POST /api/v1/movies/resolve`), plus local search history.
- **Details, Episodes & Actors**: TMDb/IMDb metadata, Bayesian ratings, Watchlist & Mark Watched/Completed toggles, Cast → Actor filmography, and TV Season/Episode browser with per-episode watched state.
- **Library & Settings**: Local-only (`IndexedDB` + `localStorage`) Continue Watching, Watch History, Watchlist, Starred Lists, Favorite Actors, JSON export/import backup, custom Backend API URL override, and quality/language preferences.
- **Technical Constraint**: No proxy server; client-side `sources/*.js` JS scrapers do not run in the browser. Streams rely on `backend_revised` SSE (`/api/v1/streams/:media_type/:imdb_id?sse=true`).

## Brand Commitments

- Name: **EzMv** (matches `EzMV` in `mobile_app` and `tv_app`).
- Visual inheritance: Built inside the existing OLED dark + Cinematic Red (`#E50914`) system documented in `.impeccable/design.json` and `mobile_app`/`tv_app` themes.
- Structural user mandate for `website/`: Primary navigation placed as a **sidebar** rather than a top bar, while keeping the **3 dashboard options (`Tamil`, `English`, `Anime`) on top**.

## Evidence on Hand

- Existing working backends and reference clients in this repository:
  - `backend_revised/` (TypeScript Hono on Cloudflare Workers: `/dashboard`, `/movies`, `/search`, `/streams`, `/subtitles`, `/actors`, `/genres`).
  - `tv_app/` & `shared_core/` (reference `StreamRanker`, `StreamPriority`, `StorageService`, `DetailsScreen`, `SeriesEpisodesScreen`, `PlayerScreen`).
  - `.impeccable/design.json` (established color, typography, shadow, and motion tokens).
- No pre-existing code in `website/` yet (greenfield web directory).
- No user accounts or cross-device cloud sync in v1 (explicitly local-only browser persistence).

## Product Principles

1. **Zero-Friction Playback First**: Pressing Play auto-selects and probes the best browser-playable stream; technical details (codecs, providers, headers) stay secondary unless the user opens the stream switcher or hits an external-player fallback.
2. **Honest Compatibility Handling**: Never leave a non-technical viewer staring at an infinite spinner or cryptic codec error — auto-skip failed links and surface a clear, friendly external-player/fallback choice when a title only has `.mkv` or header-locked links.
3. **Calm, Familiar Navigation**: Keep the persistent sidebar for app areas (`Home`, `Search`, `Library`, `Settings`) and the top switcher exclusively for the three cultural catalogs (`Tamil`, `English`, `Anime`).
4. **Local Sovereignty & Zero Cost**: All personal watch state lives locally in the browser (`IndexedDB`/`localStorage`) with portable JSON export/import and zero paid proxy or database infrastructure.
