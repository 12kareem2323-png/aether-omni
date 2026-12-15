# Obsidian compatibility for Aether on Mac

The project tracks 200 individual ports. Each row in [the editable CSV](top-200.csv) gives one plugin's scope, proposed acceptance action, expected outcome, licensing evidence and current status. [The machine-readable records](ports.json) also record declared direct dependencies, peer dependencies, Obsidian SDK ranges and minimum host versions where available.

Aether includes a tested part of 32 plugin workflows. Choose **Vault Tools → Obsidian plugin directory** to see which actions are available and where to find each one. The other 168 entries show the upstream features for reference. The directory opens on demand and supports offline search by name or description. A link to an upstream listing opens the official site. The optional **Open this note in Obsidian** button asks Obsidian to open an already registered vault using a local file path. [Obsidian URI documentation](https://help.obsidian.md/Extending+Obsidian/Obsidian+URI)

| Rank | Native capability | Remaining upstream features |
|---|---|---|
| 1 · Excalidraw | Imports version 2 drawings into live Velin boards, including pressure ink, arrows, shapes and text, and saves the complete original | Obsidian .excalidraw.md containers, unsupported shapes/styles and two-way Excalidraw export |
| 2 · Templater | Inserts a vault template at the caret, including title/date/time tokens | JavaScript, custom modules and other template expressions |
| 3 · Dataview | Live LIST and TABLE, folder/tag source, scalar projections and LIMIT | WHERE, SORT, TASK, inline DQL and DataviewJS |
| 4 · Tasks | Finds tasks across notes, filters by title/path, toggles status and displays per-page progress | Full Tasks query syntax, custom statuses and recurring dates |
| 5 · Copilot | Answers vault questions with exact passages, note links and line numbers. Includes the active draft and works offline | External agents, autonomous edits and chat history |
| 6 · Git | Named local snapshots of Markdown notes, per-note version previews and restore with a recovery snapshot | Remote sync, scheduled commits and branch management |
| 7 · Advanced Tables | Edits table cells, inserts rows or columns, adjusts alignment and applies changes with document undo | Formulas, sorting and CSV export |
| 8 · Calendar | Opens or creates the local day's ISO-dated note and follows the Obsidian daily-note folder setting | Weekly notes, custom date formats and templates |
| 9 · TaskNotes | Creates a Markdown task with a due date, lists tasks by day and saves timer intervals in frontmatter | Recurrence, custom field names and complex timer metadata |
| 10 · Claudian | Read-only questions and summaries for the open note or a selected heading, using the bundled offline model and current draft | Claude Code, external agents and vault-wide edits |
| 11 · Style Settings | Sets vault accent, reading width and paragraph spacing. Preferences survive reopening on the same Mac | Custom CSS declarations and imported Obsidian theme definitions |
| 12 · Kanban | Creates boards, adds cards and moves or reorders them by drag or menu. Moves preserve checked state and directly indented descriptions | Archive management, column configuration and advanced card fields |
| 13 · Remotely Save | Compares two downloaded folders. Saves matching notes once and keeps both versions of each conflict in a new folder | Scheduled sync, credentials and attachments |
| 14 · QuickAdd | Appends a timestamped log, task, idea or question to the selected note with undo | Macros and scripted choices |
| 15 · Iconize | Remembers emoji and tinted icons for each folder and note on this Mac | Third-party icon packs and automatic rules |
| 16 · Editing Toolbar | Customises selection controls and applies bold, italic, strikethrough or code with undo | Custom plugin commands |
| 17 · Omnisearch | Searches across Markdown and the text of imported PDFs and recognised images with highlighted excerpts | Raw unimported files and OCR of scanned PDF pages |
| 18 · Importer | Imports a Craft TextBundle with its relative images for offline reading | Lossless conversion of every vendor format |
| 19 · Minimal Theme Settings | Stores the reading typeface and accent independently in this vault | Minimal theme CSS and plugin presets |
| 20 · Outliner | Indents or outdents a list item together with its children | Structural folding and multi-item commands |
| 21 · Homepage | Opens a chosen home note when the vault loads | Per-device daily rules and multi-pane workspaces |
| 22 · Linter | Previews and removes repeated spaces in plain prose without changing YAML comments or code | Full rule profiles and automatic lint on save |
| 23 · Smart Connections | Suggests local passages by meaning, with supporting text and links to the source page | Remote providers and a hosted embedding service |
| 24 · Recent Files | Lists recently opened files in order, distinguishes duplicate page names and removes entries without deleting notes | Shared history and cross-device preferences |
| 32 · Mind Map | Displays nested Markdown headings as a scrollable tree with collapsible branches inside Info → Connections → Mind map → This note | List and paragraph nodes, pinned previews and SVG export |
| 44 · Spaced Repetition | Reveals one answer at a time for basic and reversed inline cards, ignores fenced examples and strips review comments | Scheduling, decks, cloze and multiline cards |
| 102 · Table of Contents | Copies a nested Markdown contents list from headings | Other upstream rendering and configuration options |
| 112 · Excel to Markdown Table | Converts copied spreadsheet cells with quoted tabs/newlines, alignment markers and pipe escaping to a Markdown table | Obsidian paste hooks and editor-specific preferences |
| 130 · Smart Typography | Previews smart quotes, dashes and ellipses in plain prose; protects code and Markdown control lines | As-you-type rules and language-specific configuration |
| 153 · Emoji Shortcodes | Expands 1,913 known emoji aliases with a review-before-apply preview | On-type completion and custom alias configuration |
| 171 · Reading Time | Estimates minutes for the current page at 200 words per minute, including CJK words | Per-selection status, customizable speed and output formats |
| 189 · Number Headings | Idempotent hierarchical decimal heading numbering with a preview | Roman numerals, custom formats and editor-specific integration |

See [template insertion and live query syntax](query-templates.md) for the supported tokens, clauses and upstream references. The reading and study inspector scans the current note after a pause in typing. It cancels a superseded scan and caps the displayed deck/outline at 500 entries. These tools use no model, remote API or vault-wide index. Study tools read only the body, leaving YAML metadata out of page counts.

## Ranking and provenance

On 7 December 2026 we joined Obsidian's community registry to its own cumulative download statistics by plugin ID. We sorted by descending download count, broke ties by ID and took the first 200. Counts include updates/downloads and do not measure active users. Both input files were fetched from commit `10454f648b497f21380028e88efaa953f2d6ecc0` (17:21:22 UTC). Their SHA-256 digests appear in the machine-readable records. [Registry](https://github.com/obsidianmd/obsidian-releases/blob/10454f648b497f21380028e88efaa953f2d6ecc0/community-plugins.json) · [Download counts](https://github.com/obsidianmd/obsidian-releases/blob/10454f648b497f21380028e88efaa953f2d6ecc0/community-plugin-stats.json)

All 200 listed repositories were retrieved as Git trees at pinned commits. The source scope records distinguish authoring files from distributed JavaScript and distribution-only repositories. Markmind and Thino are identified as closed source in the registry descriptions. We retrieved entry samples plus root license files from 174 projects with recognized terms. The local research archive is stored in the Aether project Archives folder. Only notices, catalog metadata and the actual small adaptations ship inside the app.

A license family describes the root text at a particular revision. A missing root license, a source reference, or a root license match does not settle the terms of assets, dependencies or code in another subdirectory. Each `reuse_route` records the next licensing check or the need for an independent implementation. Dependency records are declarations from the pinned package file, not resolved builds or security assessments. A null value means the manifest or field could not be verified. Reuse decisions apply to the individual implementation.

## Native source adaptations

- **Spaced Repetition** supplied the default inline separators, longest-first handling and exclusion of markers in inline code. Aether ports those operations to Swift and uses its own read-only review UI. [Upstream parser](https://github.com/st3v3nmw/obsidian-spaced-repetition/blob/298c19f699db4f66eb38c1775bfc7752d7c5963e/src/parser.ts)
- **Reading Time** supplied the CJK counting ranges, treatment of punctuation after CJK, 200-word rate and displayed-minute calculation. Our scalar-based Swift implementation also handles supplementary-plane code points. [Upstream counter](https://github.com/avr/obsidian-reading-time/blob/d56739f0f2a60c13432b2b219f33d19d91b60f2e/src/lib/reading-time/index.ts)
- **Excel to Markdown Table** supplied header alignment syntax, Markdown column separators and escaping logic. The Swift adapter reads bounded TSV and handles quoted newlines without splitting the cell. [Upstream conversion helpers](https://github.com/ganesshkumar/obsidian-excel-to-markdown-table/blob/f4e1494d6219a6726f5a8cc053e6cc7451da931a/src/excel-markdown-helpers.ts)

The Emoji Shortcodes adaptation uses the GitHub gemoji MIT dataset at commit `fadaeaf1f1a9be82b321316a6c5502e43138b2f6`, filtered to Unicode emoji and keyed by all published aliases. The whole dataset is loaded only after an explicit emoji action. [Pinned Unicode data](https://github.com/github/gemoji/blob/fadaeaf1f1a9be82b321316a6c5502e43138b2f6/db/emoji.json)

The current-note Mind Map follows James Lynch’s MIT-licensed preview command. Aether lays out heading branches with SwiftUI using the current Markdown draft. [Upstream preview](https://github.com/lynchjames/obsidian-mind-map/blob/48c73460c82d3ca58131bedf26fcfea74c007487/README.md) · [Upstream license](https://github.com/lynchjames/obsidian-mind-map/blob/48c73460c82d3ca58131bedf26fcfea74c007487/LICENSE)

Excalidraw imports from the public scene format through an independent Swift implementation. Tasks, Table of Contents, Number Headings and Smart Typography use independent implementations of portable Markdown behavior. License notices for the adapted code are bundled in [Resources/Obsidian](../../apps/apple/Demo/Resources/Obsidian).

## Run the acceptance checks

Run these commands from the repository root on macOS with the Xcode command line tools, Swift 6 and Python 3.10+ installed.

```sh
python3 compatibility/obsidian/verify.py
python3 compatibility/obsidian/verify.py obsidian-excel-to-markdown-table
python3 compatibility/obsidian/verify.py dataview
```

The first command verifies all 200 provenance records against the bundled directory and runs the supported capabilities with synthetic notes. To include inference with a packaged local model, set `AETHER_TEST_MODEL_DIR` to the app’s `Contents/Resources/LocalAssistant` folder. Each row has its own runnable acceptance command. A pending port prints its fixture and expected result and exits with code 2. Each passing check covers the native features described in its row.

## Continue one port

Use its pinned source link, license, direct-dependency record, fixture action and observable result in `ports.json`. Port the feature into the native editor. Add a test under `tests/NativePortChecks.swift` or route the runner to a suitable integration test for features involving files or services. Update the record and bundled directory together only after the feature works from its normal app entry point. Keep upstream executable plugins out of the app bundle.

## Source archives on this Mac

The project Archives folder contains **Obsidian plugin sources 2026-12-07**. It holds 175 complete upstream source trees compressed by GitHub, plus a compact source-and-tests archive for Image Converter that excludes the upstream gallery of large example images. All 176 archives together take 1.35 GB of disk space. They are kept outside the app bundle. Each archive has a SHA-256 checksum and an immutable commit recorded in [the source receipts](source-receipts.csv). The remaining 24 records require individual licensing/source assessment. The per-plugin contract for each remains available for an independent native port.

To retrieve an eligible pinned release tree without installing it:

```sh
python3 compatibility/obsidian/fetch_source.py obsidian-reading-time --into /tmp/obsidian-source-review
```

This fetcher stores compressed archives and never executes their contents. It checks gzip integrity, bounds each transfer and writes a checksum receipt.
