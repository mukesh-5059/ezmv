---
version: 1
slug: "website-src-pages-detailspage-tsx"
primary_target: "website/src/pages/DetailsPage.tsx"
related_targets: []
---

# EzMv Movie Details Surface Brief

- **Scope & Mode**: `website/src/pages/DetailsPage.tsx` (`web`, **Operate** mode) — single-title Movie Details viewport + TV Details consistency + unified `~192px` poster scale across all browsing grids/lanes.
- **Audience & Job**: Non-technical friends and family deciding whether to watch a movie, hitting Play/Resume, toggling Watchlist/Watched, or browsing Cast without clutter or empty voids.

## Direction contract

- **THESIS**: A seamless `100vh` full-bleed cinema backdrop with the unified `192px` poster and action bar anchored above a spaced bottom Cast strip, refusing half-height cutoff banners and fake genre-recommendation grids.
- **OWN-WORLD**: Inherited EzMv OLED Dark + Cinematic Red system (`.impeccable/design.json`) in `Iosevka`: `#07080B` ground, `#0E1015` sidebar, `#131418` cards, `#E50914` primary Play CTA, `#FFFFFF`/`#E0E0E6`/`#9E9EA7` text hierarchy, tabular numerals on ratings/runtime.
- **STORY**: Viewers land directly in the movie's atmosphere, scan rating/year/runtime/genres and synopsis beside the `192px` poster, act immediately (`Play Now`, `Watchlist`, `Mark Watched`), or explore spaced Cast portraits along the bottom edge.
- **FIRST VIEWPORT**: Inside the `220px` left sidebar shell, the movie backdrop spans `min-h-screen` with directional `#07080B` scrims; `Back` sits top-left, the `192px` poster (`w-40 sm:w-48`) and metadata/actions stack in the lower-middle band, and a hairline-separated `Cast` row (`w-20 h-24`, `gap-5`) anchors the bottom edge inside the viewport.
- **FORM**: Option 1 (`Full-Bleed Theater & Bottom Cast Strip`), #6 of 7 on the ordered structural list (`seed:f8dc56b1ddf7d4f0`).
- **FINISH**: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
