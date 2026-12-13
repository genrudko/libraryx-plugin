# AlReaderX → LibraryX: acceptance matrix
Reference: verified AlReaderX 1.33 APK 2507171 SHA256 f7792545653ce315a2803a426d4f7a68cb00cb7fa321f193f87f430ce0a209ed, decompiled Java and binary XML; previous LibraryX_RE_SPEC_v0.1 (2026-09-29). Scope: local simple library (LibraryStateSimple / UnitLibrarySimple / AdapterLibrarySimple / WorkReadSimple), associated settings, scan and reading integration. Legacy library, OPDS, general file browser and Android system settings are distinct surfaces; inventory separately rather than silently claiming parity. Version 1.37 unavailable. Status initially OPEN for every row until checked; no release gate by aggregate test count.
Final qualification status and evidence: [Russian acceptance matrix](PARITY_MATRIX_RU.md). The initial gap column below is the baseline inventory, not current status.
| ID | Original behavior / source | LibraryX beta.1 gap | Acceptance |
|---|---|---|---|
| V01 | Root, filter overview: bookroot / metadata / bookroot_tile2 | tile ignored | root and filter grid, icons, labels, counts |
| V02 | Author/series/letter: getViewFirstLetter | list only | all levels mode switch and hit targets |
| V03 | Folder/goto/title/book mixed items: getViewFolders/getView | flat folders; book-only grid | correct layout and navigation for mixed items |
| V04 | Metadata vs simple vs tile, global dialog pref | stale parent mode | mode retained in all open/reopened views |
| V05 | Radio filter views special geometry | generic choice view | specialized values, count/selected state |
| V06 | Header tap up, hold root; right prev/next hold first/last | incomplete | test controls and search back |
| V07 | Book metadata and progress getLeftInfo/getRightInfo | date missing, repeated series | date/time/percent, no duplication |
| V08 | Book properties, favorites and context | partly native | read/info/delete/goto/favorite paths |
| V09 | Bookshelf mode conditional devAll0 | not implemented | device eligibility; no false E-Ink control |
| N01 | Root catalog and direct/combined filter list | only combined | both settings and correct ordering |
| N02 | First-letter thresholds -1/512/2048/16384 | jump only | actual intermediate buckets |
| N03 | Authors no author / mixed books / expand series | no mixed level | author books, optional expand, series subgroup |
| N04 | Series letter → series → books | no letter level | threshold, numeric series sort |
| N05 | Titles letter → books | grouped duplicate titles | direct books, correct ordering |
| N06 | Folders card/root → nested subfolders+books | flat list | hierarchy, mixed, folder context |
| N07 | Random mode with next random button | opens properties only | random list reroll, filters |
| N08 | Last100 state | no view | 100 most recent indexed books (availability conditional) |
| N09 | Goto author/series/folder | folder missing; author indirect | direct relevant book list |
| N10 | Search root + per-level arrSearchStr | local search only | scoped search inherited in descendants |
| N11 | Back restores visible position and query | in-session partially | navigation stack and restart restore |
| N12 | Page limit and previous/next logical blocks | UI screen pages only | configurable block page semantics |
| N13 | Persist sort flags by mode | shared preference | independent all/authors/series/titles/folders |
| N14 | Filename, size, extension sort in folders | absent | all three and file date |
| F01 | Language/format persistent across queries | basic | counts after other filters; retained state |
| F02 | Genre neutral/include/exclude and bitmask semantics | tags, not grouped taxonomy | AND/exclusion; mapping difference documented |
| F03 | Exact scan timestamp (scandt) | added date day | batch timestamp and label |
| F04 | File novelty cumulative 7/14/31/92/183/365d | exclusive buckets | source-based boundaries |
| F05 | Additional filter addonupper | broad text | source field mapping and matching |
| F06 | Clear all filters | present | reset from catalog; preserve ordinary search |
| F07 | Filter applied on root, groups, folder, random, goto | some goto paths bypass | test each |
| S01 | Scan root, selected subfolder, cancellation | root only | incremental scan + selected path + progress |
| S02 | Clear database confirmation | missing | safe index reset preserves favorites/files |
| S03 | Scan settings: hidden, nomedia, extension list | absent | policy and tests |
| S04 | Supported formats/archives, simple types | KOReader providers | document engine constraints and test |
| S05 | Duplicate hiding and preferred newer copies | absent | non-destructive identity policy, no false merges |
| S06 | Alias/nickname normalization, Cyrillic sort | absent | inspect original alias semantics; explicit mapping |
| S07 | Folder bookmarks / remove / scan | absent | persistent folder shortcuts |
| S08 | Copy external file to internal | Android-specific | applicable storage model; safe equivalent if needed |
| R01 | Tap open vs properties, alternate in context | fixed properties | both preferences |
| R02 | Last-read history/date/percent live | updated on scan | update on document close, retain existing history |
| R03 | Book delete eligibility, confirmation | weak checks | current book protected, missing file handling |
| R04 | Six favorite categories, custom names | six fixed | rename + multi-membership |
| R05 | Reader return to same view | tested beta.1 | reopen/return from reader and restart |
| R06 | Missing file metadata / preview | limited | safe no-open and explicit stale status |
| P01 | Performance: indexed queries, bounded covers and logical pages | all rows loaded | test limits and no unbounded cover cache |
| P02 | E-Ink repaint and input | SDL only | simulator + physical-device gate |
| P03 | Original exact screenshot matching | partial | side-by-side at 600x800 and scaled PW5 |
| P04 | 1.37 newer UI | unavailable | APK required to confirm new changes |
