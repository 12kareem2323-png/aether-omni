# Aether Omni

Aether opens a folder of Markdown files as a notebook. Use the [Mac notebook](apps/apple/Demo/README.md) to write, sketch with Velin, find a phrase in a recording or ask a question about a passage. Your pages remain editable with a text editor.

[Try the notebook](https://12kareem2323-png.github.io/aether-omni/#notebook) · [Watch one minute](https://12kareem2323-png.github.io/aether-omni/#tutorial) · [Download for Mac](https://github.com/12kareem2323-png/aether-omni/releases/tag/v0.11.1) · [Design decisions](docs/Notebook-design.md)

[![Watch a one-minute walkthrough of the Mac app, from a class note to a force diagram and a linked mind map.](docs/assets/tutorial-poster.webp)](https://12kareem2323-png.github.io/aether-omni/#tutorial)

### Follow the physics lesson

[Start the exercise in your browser](https://12kareem2323-png.github.io/aether-omni/#practice). Mark the matching forces and write your prediction below the sketch. Open **Check your prediction** to compare it with the explanation. Only your own work goes into the download. Click **Resume practice** to revisit the exercise in this browser.

- **Save for Mac** packages the open note and its editable Velin drawings. In Aether Omni 0.11.1, choose **File → Import Notes and Files…** (⇧⌘I) and select the ZIP or the entire expanded folder. You can also drag it onto **All Notes**. If your browser supports sharing ZIP files, **Share ZIP…** opens the system picker. You can move arrows, change labels and add strokes. The import is a separate local copy.
- **Save note + drawings** keeps a Markdown page and SVG images for other apps. For a text-only note choose **Save .md**.

To practise offline, choose **Help → Aether in 60 Seconds…** on your Mac. Use Space to pause or continue. **Create practice note** gives you a fresh whiteboard.

To explore the full notebook from the film, follow these steps.

1. Download the [Physics Studio sample](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.11.1/Aether-Physics-Studio.zip). Unzip it and use **Open Vault** to select the **Physics Studio** folder.
2. Open **Balanced forces** to see the finished sketch. Click **Why?** beside **Newton’s first law** to compare both passages.
3. For a fresh page, start **Quick Class**, type a sentence under **Key ideas**, then enter `/whiteboard` on its own line. Press Return and click the grid in the board toolbar to insert a diagram. Click below it to keep writing.

Jump to [the whiteboard](https://12kareem2323-png.github.io/aether-omni/?step=whiteboard#tutorial), [the link between two notes](https://12kareem2323-png.github.io/aether-omni/?step=auto-link#tutorial) or [the vault map](https://12kareem2323-png.github.io/aether-omni/?step=vault-map#tutorial). The website shows a closer view on phones. Use **Copy link** during playback to share the current step.

[Save the portrait video](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.11.1/Aether-Omni-60s-Feed.mp4) · [Save the full 1080p video](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.11.1/Aether-Omni-in-60-seconds.mp4) · [English captions](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.11.1/Aether-Omni-in-60-seconds.srt)

The film was recorded in Aether Omni 0.11.0 using sample notes.

## Mac preview

Aether Omni 0.11.1 (build 35) is available for macOS 15 or later on Apple silicon and Intel. Local builds use an ad hoc signature. Gatekeeper can block downloaded copies without Apple notarisation.

- Choose **Linked folders** for a folder kept offline in Google Drive, OneDrive, iCloud Drive, Dropbox or another local sync service. Review a copy before transferring a notebook.
- Pick **Vault Map** for a brain-shaped overview. Select a dot, drag it, zoom in or use **1 hop** to see its closest neighbours. **Network** spreads the same notes out by their links.
- Use **Study Tutor** on this Mac. For optional online help, **Ask ChatGPT** lets you select up to five notes, edit the exact question and excerpts, and send them through your own Codex connection. [Connection and privacy guide](docs/Connections.md)
- Choose an emoji or a coloured symbol beside a note title, or right-click a folder. In **Settings → Workspace**, change sidebar colours and reduce motion independently.
- Press **⇧⌘N** to start a class page. Recording stays off until you choose it.
- Try **⌘K** and type `What is gravitational potential energy?`, `theme northern` or `find acceleration`. Highlight a phrase in the editor and press **⇧⌘J** to study it.
- A suggestion appears as you write. **Tab** accepts it. **Escape** dismisses it. Try `10 plus 5` or `/today`.
- With automatic links enabled, Aether can add a wiki-link to a saved page after an edit or class. **Why?** shows the source. Remove an unwanted link in its menu or switch off automatic linking in Settings. The linked files are ordinary Markdown.
- Ask a question ending in **?** from the library, or press **⇧⌘F** and **⌘Return** for answers from your own sources. **Google** and **Scholar** are separate web searches you choose explicitly.
- Type `/whiteboard` to draw between paragraphs. Use the page menu to export a standalone HTML file with optional drawings. Exporting saves a local copy.
- See [Mac distribution and verification](docs/Mac-release.md) for checksum, signature and model checks.

## Build and run

Use stable Rust, an OS C/C++ toolchain and Git. The shell bootstrap runs on macOS or Linux. On Windows use the MSVC Rust toolchain, Visual Studio C++ Build Tools and the Cargo commands below. Put the development checkout and test vault on a local disk. The command-line tool keeps its SQLite database in the vault’s hidden `.aether` folder. The Mac app uses a separate search cache on each Mac.

```sh
scripts/bootstrap_dev.sh --no-models
mkdir -p "$HOME/Aether Trial"
cargo run --locked --bin aether -- import "$HOME/Aether Trial" "Physics/Week 1" core/aether-core/tests/fixtures/lecture.pdf
cargo run --locked --bin aether -- search "$HOME/Aether Trial" Torque
cargo run --locked --bin aether -- reindex "$HOME/Aether Trial"
```

Run `scripts/bootstrap_dev.sh` for tool setup with both models, or `--models-only` for the downloads alone. The two pinned files total 1,691,361,931 bytes. The script verifies SHA-256 before exposing a download, rechecks existing files on subsequent runs and preserves a mismatched file for inspection. Set `AETHER_MODEL_DIR` to select a local model folder outside cloud sync. The default for a development checkout is `.local/models`. The script installs the project's UniFFI generator into Cargo's binary directory. It builds sqlite-vec directly into the Rust library.

On a Mac with the macOS 26 SDK or newer, run `scripts/build_mac_demo.sh` to build the ad-hoc signed Mac notes workspace for that Mac. Pass an absolute path ending in `.zip` to create a portable archive. The no-argument build uses the local user cache to avoid file-provider metadata on signed bundles. Use the ZIP for cloud folders. The demo unlocks a folder through the local file chooser and writes into it for the current session. The iOS package has a drop component, while the executable demo targets macOS.

## Verify the Mac notebook

Run `scripts/test_mac_notes.sh "/absolute/path/to/Aether Omni.app"` after a local build. The checks compile the current app sources against the generated Swift bindings, then exercise the packaged local models, Rust library and Velin bridge. The full suite uses a synthetic English voice and temporary vaults. The default build location also works with no argument. Keep `AETHER_BUILD_DIR` the same in both steps.

On a Mac without downloaded models, `scripts/test_mac_notes.sh --no-models` builds the dependencies, compiles the same Swift app and reports which checks still require the models at runtime. For a focused check, set `AETHER_CHECK_PATTERN` to a regular expression matching check names. For example, `AETHER_CHECK_PATTERN='ClassPreview|NotePreview' scripts/test_mac_notes.sh --no-models` exercises class templates, dates, navigation and saved links.

## Input handling

| Drop | Files written and searchable content |
|---|---|
| PDF | pdf-inspector checks the document, unpdf extracts Markdown and embedded image resources, and the original PDF is kept alongside the note. A scan may yield images with little searchable body text. |
| Image | Original bytes and a Markdown image reference. The Mac demo uses local Apple Vision for OCR. Other hosts may supply recognized text, and the desktop Rust path can invoke Tesseract if installed. Missing OCR leaves a labelled image note, searchable by title. |
| Craft | Accepts Markdown, a Markdown export ZIP, TextPack ZIP or a Markdown TextBundle folder. Package structure, local asset references and original Markdown bytes are retained for supported exports. Private Craft package formats, styled blocks absent from an export and remote assets require separate adapters. |
| Web | Fetches bounded HTML over HTTP(S) or accepts the HTML selection supplied by the native browser. htmd converts it into offline Markdown. Ordinary relative links are resolved against the final URL. Referenced online media stays remote. The native bridge accepts session ID and elapsed milliseconds for a timestamped clip. |

Every successful import creates a fresh, uniquely named folder under the chosen destination. This keeps attachments adjacent to their notes and prevents collisions. A deliberate second drop creates a second copy. Invalid packages are discarded before publication. If indexing fails after the files have been published, the receipt lists the saved paths and a rebuild instruction. Reindex after editing notes outside Aether in this starter.

## Core and native surfaces

- `core/aether-core/src/ImportPipeline.rs` handles conversions, restricted package paths, staged publication and the index receipt. The UniFFI `import_drop` record API accepts selection HTML or native OCR text for clients that already have it.
- `markdown_ast.rs` retains source bytes, reads YAML independently and uses comrak for semantic Markdown traversal. Replacing a body preserves the original frontmatter bytes. The richer source-patch editor and incremental parser are later milestones.
- `capture_pipeline.rs` has a PCM recorder worker, sample-clock continuity checks, a bounded analysis channel and a slide-change gate. The Mac lecture UI uses AVAudioRecorder, a local Whisper worker and Qwen to write source-linked class briefs. The live catch-up action transcribes up to five minutes of microphone audio while recording continues. System screen capture is future work.
- `index.rs` opens the bundled SQLite engine, registers sqlite-vec, creates a vector table, and indexes the imported Markdown using FTS5. The CLI currently performs lexical searches. A future embedding worker will populate the vector table and implement hybrid ranking.
- `apps/apple` provides the Swift package and the Mac demo sources. `apps/android` compiles the generated Kotlin SDK against JNA. Its version catalog records the Backdrop dependency for the future Compose shell. `apps/windows` compiles and analyses the generated .NET bindings. The latter two checks exercise language interop without presenting a native phone or Windows UI.

## Verification commands

```sh
cargo fmt --all --check
cargo clippy --workspace --locked --all-targets --features collaboration -- -D warnings
cargo test --workspace --locked
cargo build --workspace --locked --features bindgen
actionlint .github/workflows/ci.yml
shellcheck scripts/*.sh
```

Use `scripts/test_mac_notes.sh --no-models` to check the Swift 6 notebook and Velin integration without staging weights. This variant compiles the tests which need weights and reports those skipped at runtime. Run `scripts/test_mac_notes.sh "/absolute/path/to/Aether Omni.app"` with the same build directory as the Mac build for the full run.

The workflow builds the Rust core and generates native bindings on Linux, Windows and macOS. On the respective runners it also checks Kotlin, C# and Swift. Public repositories get the standard hosted matrix. Private repositories can enable it with the repository variable `AETHER_ENABLE_PRIVATE_CI=true`, subject to their own billing allowance. No hosted service is needed to use the import demo.

See the [architecture diagram](docs/architecture.mmd) and [dependency decisions](docs/DEPENDENCIES.md). In the handoff archive, the four-part master prompt lives beside this workspace in the Notes directory.

## Earlier import preview checks

On the development Apple Silicon Mac, 13 Rust integration tests passed. The project generated Swift, Kotlin and C# bindings. A Swift client imported the PDF fixture through the native library and found the expected text and lecture timestamp. A synthetic image also passed through Apple Vision and the Swift bridge. The saved note retained the lecture timestamp, and an FTS5 query found its recognized text. Kotlin compiled under Gradle and the generated C# library built with the .NET 8 SDK. The Mac drop view built with the macOS 26.5 SDK. The optional MLX target resolved, but compiling its shaders requires the Metal compiler, which is absent from the installed Command Line Tools. The desktop import app runs independently of MLX.

A separate offline smoke test used the installed whisper.cpp and llama.cpp tools and the bootstrap weights. The synthetic speech described a 10 N force acting at 2 m. Whisper transcribed the numbers and Qwen summarized the result as 20 N·m. This test did not exercise a two-hour capture, speaker separation, class-time retrieval or native inference on a phone. The repository’s Actions tab shows current hosted CI results. The original import preview was a local arm64 build, signed ad hoc.
