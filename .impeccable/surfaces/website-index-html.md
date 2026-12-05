---
version: 1
slug: "website-index-html"
primary_target: "website/index.html"
related_targets: ["website/src/App.tsx"]
---

# EzMv Web Surface Brief

- **Scope & Mode**: `website/` (`web`, **Operate** mode) — full streaming client (`Home`, `Search & Lists`, `Details / Episodes / Actor`, `Player`, `Library`, `Settings`).
- **Audience & Job**: Non-technical friends and family landing directly on the Home dashboard to resume watching or discover and play titles in one click.
- **Constraints**: Zero proxy server, zero user accounts, browser-local persistence (`IndexedDB` + `localStorage`), free static hosting.

## Direction contract

- **THESIS**: A persistent `220px` left-sidebar workspace with top `Tamil | English | Anime` catalog pills and an immediate `62/38` Hero + `Pick Up Watching` split above the fold, refusing generic full-bleed top-nav streaming clones that bury active watch progress below endless poster rows.
- **OWN-WORLD**: Inherited EzMv OLED Dark + Cinematic Red system (`.impeccable/design.json`): `#07080B` ground, `#0E1015` sidebar/rails, `#131418` cards/inputs, `#1C1D24` elevated surfaces, `#E50914` primary action & active indicator, `#FFFFFF`/`#E0E0E6`/`#9E9EA7` text hierarchy, tabular numerals on durations/scores, and crisp border/scale focus feedback (`200ms cubic-bezier(0.2, 0, 0, 1)`).
- **STORY**: Viewers immediately see the 3 cultural catalogs at top, their active resume queue beside the featured title, and click Play knowing the fastest browser-compatible stream is selected automatically (with a manual Switch Source and External Player option one click away).
- **FIRST VIEWPORT**: `1440x900` desktop opens with a `220px` left sidebar (`EzMv` mark, `Home`, `Search & Lists`, `Library`, `Settings`, local library count), a `68px` top bar (`Tamil | English | Anime` segmented switcher + search input), a `62/38` split row featuring a `390px`-tall widescreen Hero (`Play Now`, `+ Watchlist`, `Details`) alongside a 3-card `Pick Up Watching` stack (`16:9` thumbs with progress bars, or `New & Popular Picks` when empty), and the first horizontal poster lane (`Trending`) visible below.
- **FORM**: Option 1 (`Split Hero & Resume Stack`), #5 of 7 on the ordered structural list (`seed:3a84960cc9868ff4`).
- **FINISH**: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
