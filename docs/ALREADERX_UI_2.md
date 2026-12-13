# LibraryX 2.0 — AlReaderX library UI

## Scope and evidence

Baseline: LibraryX v0.4.7-beta, commit f9e06ba. The UI is being rebuilt without
forking KOReader or replacing LibraryX's SQLite/indexing/metadata layer.
The reference is the supplied AlReaderX 1.37 build 2612031 APK, not a generic
Android design. Independently reimplemented from structure and dimensions; no
APK resources, icons, executable code or fonts are distributed.

Inspected resource layouts:
- openfile (0x7f0d00b0), openfile_onyx (0x7f0d00b2);
- listview_item_bookroot and 2i/metadata variants (0x7f0d004c–004f);
- listview_item_file (0x7f0d0053), listview_item_file_metadata (0x7f0d0054);
- listview_item_file_tile2_2i (0x7f0d005a);
- library_contextmenu (0x7f0d0046), library_settings (0x7f0d0047);
- bookinfo (0x7f0d0025).
Root order from AdapterLibrarySimple.getFromBaseRoot. Resource layout values
vary with Android configuration. Representative logical dimensions: dialog
margin 6, scrollbar 4, confirm bar 56–76, metadata cover 74x112/80x120/85x128,
simple cover 74x74, tiles 96x144/112x168/130x196, root icon 64, title 18–21.
The current geometry adapts the shorter screen side and uses page navigation
rather than animated Android scrolling. No claim of pixel-perfect equivalence.

## Alpha 1

- Independent InputContainer surface and layout engine for the catalog and books.
- Root ordering follows reference; LibraryX-specific last book, favorites,
  filters and settings remain reachable in overflow.
- Metadata cards, simple rows and tiles. Mode persisted in LibraryX settings.
- Page navigation, A–Z, sort, search and existing catalog callbacks.
- Custom flat context and view-mode popup; existing book details made full-screen
  and borderless. Read, book info, delete with confirmation, navigation,
  favorites retained. Android-specific copy-to-internal action not implemented.
- Visible-page-only cover loading; stale cache records ignored by file
  size/mtime. No persistent new cover cache yet.
- Existing legacy renderers remain in source for comparison but are not used
  for the active main catalog/list.
- Existing database/schema/scanning/sync untouched. Native KOReader keyboard,
  confirmation, settings and some secondary dialogs deliberately still used.

## Verification

41 Lua test files passed (including new geometry test and revised legacy
architecture assertions); syntax check, package manifest and diff check passed.
SDL KOReader on isolated Linux runtime: 600x800, Russian, 12 synthetic FB2.
Actual scan indexed 12/12, 0 errors; root, list and second page rendered;
metadata/simple/tile mode transitions, real embedded JPEG covers, context
popup and book information rendered. Test screenshots and logs are in
/home/admin/work/libraryx-2-live/reports and /home/admin/work/libraryx-2-live.
No physical Kindle test, no direct screenshot comparison with the running
original AlReaderX 1.37 yet. Root/layout densities, icons and secondary dialogs
require further parity work; validate E-Ink refresh, rotation, long catalogs,
search and reader return on device before beta. Not a stable release.

## Alpha 2 — measured visual parity pass (2026-12-13)

Correction to the Alpha 1 reference provenance: its claimed 1.37 resource
inspection is not independently reproducible from the archived APK. The
verified original available on VPS, and currently served by the official
download URL, is AlReaderX 1.33 (2507171). The 1.37 forum attachment
36690179 returned HTTP 403. Do not treat 1.37 UI parity as proven.

Actual Android 11 emulator, 600x800, density 160, E Ink theme and Monochrome
EInk adaptation. The original opened the same 12 synthetic FB2 fixtures
alongside its pre-existing test books. Reference screenshots in
/home/admin/work/libraryx-2-live/reference/: root-eink.png, books-eink.png,
simple-eink.png, tile-eink.png, context-eink.png, options-eink.png,
fixture-books-eink.png, fixture-details-cover.png.

Reworked from measured screenshots:
- Separate outlined main and footer panels, header icons and thin rule.
- Right navigation rail (74/600 logical pixels plus margin), home/up/down
  and position thumb; bottom strip only overflow, sort/count, close.
- Root order matching 1.33; independently authored SVG outline icon set.
- Metadata rows: 5 complete cards per 600x800 screen, left cover and
  title/author/genre/format stacked on right. Simple list: 8 rows, no covers.
  Tile: three columns, overlay on cover, 2 complete rows at 600x800.
- Narrow anchored contextual menu and mode switches.
- Scrollable book detail panel: cover left, title/author right, metadata
  below, three footer icons.
- Root home navigation tested in actual SDL KOReader.
- Alphabet jump retained by holding home; legacy settings and recent
  shortcut in overflow. No destructive clear-DB action added; global
  cross-catalog filter semantics remain the existing LibraryX behavior.
- Page-based lists intentionally avoid partial next rows and smooth
  scrolling to suit E-Ink. Android system status bar not copied.
- Native NotoSans and independently drawn icons approximate original
  Roboto rendering; no extracted fonts/assets distributed.
- No changes to index, schema, sync or reader engine.

Verification: 41 test files passed; actual Linux SDL KOReader at 600x800
rendered all three modes, loaded fixture covers, navigated to page 2 and
home, opened contextual menu and book detail. Screens in
/home/admin/work/libraryx-2-live/reports/final-*.png. Physical Kindle,
full long-catalog stress, secondary settings/search/favorite dialogs and
1.37 comparison remain unqualified. The fixture description is absent
in the current index although the original displays it; metadata ingestion
was not changed in this visual pass.

## 2.0.0-beta.1 — integrated UI and catalog qualification

Secondary settings, sort radio popup, favorite selection, alphabet
navigation and filter screens now use LibraryX surfaces. Native keyboard,
number entry, destructive confirmation and host settings menu remain native.
Global filter criteria are stored in KOReader settings, AND across categories,
with positive/negative genres. Root counts, author/series/title/folder and
book listings use the filtered set. Title groups use distinct title names.
Author-specific series use their own group, not the global same-name series.
Repeated sorting is in-place and search-aware. No catalog LIMIT 10000.
No DB schema change. Existing user database remains compatible.

Runtime proof:
- /home/admin/work/libraryx-2-beta-qa/qa.log, reports/ (600x800);
- /home/admin/work/libraryx-2-beta-qa-pw5/qa.log, reports/ (1236x1648).
- 11/11 scenario groups passed on each resolution after KOReader's
  first-start migration notification had cleared. Initial probe runs were
  interrupted by a top-level host notification, not counted as passes.
- 12 real FB2 fixtures indexed with cover images; read and return; favorites;
  Cyrillic search; sort/reverse; modes; filter counts; settings; actual
  staged archive extraction with nested SVG assets.
- 12017 catalog entries, 12005 simulated database-only records. Opening
  and searching the large catalog took 0.492/0.540 CPU seconds on VPS;
  Lua heap at measurement ~33.5 MiB, after close+GC ~18–19 MiB.
  These are not Kindle wall-time or total process RSS estimates.
- 42 Lua test files, syntax checks, package and ZIP integrity checks.
- Test probe in tools/eink_qa_probe.lua, never installed in release ZIP.
- Physical PW5 and true E-Ink refresh remain to be tested.

No change to the original 0.4.7-beta main branch.
