# Aether Omni

Aether is a local-first notes app. The Mac workspace is organised around folders, pages and an editor. Import, lecture recording and whiteboards support that workspace. See the [Mac notes workspace](apps/apple/Demo/README.md) for the 0.9.0 Mac preview. It opens Obsidian Markdown vaults in place and includes wiki-links, backlinks and a page editor with block controls.

[Project website](https://12kareem2323-png.github.io/aether-omni/) · [Download the Mac preview](https://github.com/12kareem2323-png/aether-omni/releases/tag/v0.9.0)

In an open paragraph, type `10 plus 5` and press **Tab** to add ` = 15`. Type `/today` and press **Tab** to insert the date. After a few words, type a space and pause for a short continuation from the bundled Qwen model. You can keep typing, dismiss the suggestion with Escape or turn it off under **Text style → Writing Suggestions**. The model runs on your Mac.

The Apple Silicon developer preview targets macOS 15 or later. Its ad-hoc signature has no Apple notarization ticket, so Gatekeeper may block a downloaded copy. The release includes a SHA-256 checksum. The [writing studio guide](apps/apple/Demo/README.md) covers linked whiteboards, local class briefs, vault tools and importing files.

## Build and run

Use stable Rust, an OS C/C++ toolchain and Git. The shell bootstrap runs on macOS or Linux. On Windows use the MSVC Rust toolchain, Visual Studio C++ Build Tools and the Cargo commands below. Put the development checkout and test vault on a local disk. The starter keeps its derived SQLite database under the vault’s hidden `.aether` folder.

```sh
scripts/bootstrap_dev.sh --no-models
mkdir -p "$HOME/Aether Trial"
cargo run --locked --bin aether -- import "$HOME/Aether Trial" "Physics/Week 1" core/aether-core/tests/fixtures/lecture.pdf
cargo run --locked --bin aether -- search "$HOME/Aether Trial" Torque
cargo run --locked --bin aether -- reindex "$HOME/Aether Trial"
```

Run `scripts/bootstrap_dev.sh` for tool setup with both models, or `--models-only` for the downloads alone. The two pinned files total 1,691,361,931 bytes. The script verifies SHA-256 before exposing a download, rechecks existing files on subsequent runs and preserves a mismatched file for inspection. Set `AETHER_MODEL_DIR` to select a local model folder outside cloud sync. The default for a development checkout is `.local/models`. The script installs the project's UniFFI generator into Cargo's binary directory. It builds sqlite-vec directly into the Rust library.

On a Mac with the macOS 26 SDK or newer, run `scripts/build_mac_demo.sh` to build the ad-hoc signed Mac notes workspace for that Mac. Pass an absolute path ending in `.zip` to create a portable archive. The no-argument build uses the local user cache to avoid file-provider metadata on signed bundles. Use the ZIP for cloud folders. The demo unlocks a folder through the local file chooser and writes into it for the current session. The iOS package has a drop component, while the executable demo targets macOS.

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

The workflow builds the Rust core and generates native bindings on Linux, Windows and macOS. On the respective runners it also checks Kotlin, C# and Swift. Public repositories get the standard hosted matrix. Private repositories can enable it with the repository variable `AETHER_ENABLE_PRIVATE_CI=true`, subject to their own billing allowance. No hosted service is needed to use the import demo.

See the [architecture diagram](docs/architecture.mmd) and [dependency decisions](docs/DEPENDENCIES.md). In the handoff archive, the four-part master prompt lives beside this workspace in the Notes directory.

## Local build evidence

On the development Apple Silicon Mac, 13 Rust integration tests passed. The project generated Swift, Kotlin and C# bindings. A Swift client imported the PDF fixture through the native library and found the expected text and lecture timestamp. A synthetic image also passed through Apple Vision and the Swift bridge. The saved note retained the lecture timestamp, and an FTS5 query found its recognized text. Kotlin compiled under Gradle and the generated C# library built with the .NET 8 SDK. The Mac drop view built with the macOS 26.5 SDK. The optional MLX target resolved, but compiling its shaders requires the Metal compiler, which is absent from the installed Command Line Tools. The desktop import app runs independently of MLX.

A separate offline smoke test used the installed whisper.cpp and llama.cpp tools and the bootstrap weights. The synthetic speech described a 10 N force acting at 2 m. Whisper transcribed the numbers and Qwen summarized the result as 20 N·m. This test did not exercise a two-hour capture, speaker separation, class-time retrieval or native inference on a phone. The repository’s Actions tab shows current hosted CI results. The Mac demo is a local arm64 build, signed ad hoc.
