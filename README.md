# Aether Omni

[![Aether Omni on Mac, Android, Apple Watch and Wear OS](docs/assets/guides/desk-to-wrist.jpg)](https://12kareem2323-png.github.io/aether-omni/guides.html)

## From desk to wrist

**Aether Omni now has previews across Mac, iPhone, iPad, Apple Watch, Android phones, tablets, foldables and Wear OS.** Take a class note, put a sketch between paragraphs or save a task from your watch. Choose a device below for its screenshots, short video and written tutorial.

[**Open the tutorials**](https://12kareem2323-png.github.io/aether-omni/guides.html) · [Read on GitHub](docs/Device-guides.md) · [Offline pack and individual PDFs](https://github.com/12kareem2323-png/aether-omni/releases/tag/device-guides-0.12.0) · [Printable guides](https://12kareem2323-png.github.io/aether-omni/assets/guides/Aether-Omni-Device-Guides.pdf) · [Try a note in your browser](https://12kareem2323-png.github.io/aether-omni/#notebook)

| Tutorial | Try this | Availability |
| --- | --- | --- |
| [Mac](https://12kareem2323-png.github.io/aether-omni/guides.html#mac) | Take a class note and draw the forces | [Mac ZIPs](#download-the-mac-preview) · macOS 15+ |
| [iPhone](https://12kareem2323-png.github.io/aether-omni/guides.html#iphone) | Write above and below a sketch | [Xcode source](docs/Mobile.md#run-the-companion) · iOS 18+ |
| [iPad](https://12kareem2323-png.github.io/aether-omni/guides.html#ipad) | Save a beam calculation beside your library | [Xcode source](docs/Mobile.md#run-the-companion) · iPadOS 18+ |
| [Apple Watch](https://12kareem2323-png.github.io/aether-omni/guides.html#apple-watch) | Capture a task and check delivery to iPhone | [Xcode source](docs/Mobile.md#run-the-companion) · watchOS 11+ |
| [Android phone](https://12kareem2323-png.github.io/aether-omni/guides.html#android-phone) | Move a load in Beam Lab and save the working | [Android or Lite APK](#download-the-android-preview) · Android 8+ |
| [Android tablet](https://12kareem2323-png.github.io/aether-omni/guides.html#android-tablet) | Import a class folder and check off tasks | [Android or Lite APK](#download-the-android-preview) · Android 8+ |
| [Samsung Galaxy Z Fold](https://12kareem2323-png.github.io/aether-omni/guides.html#galaxy-fold) | Add a checklist in tabletop mode | [Android or Lite APK](#download-the-android-preview) · Android 8+ |
| [Samsung Galaxy Watch and other Wear OS watches](https://12kareem2323-png.github.io/aether-omni/guides.html#wear-os) | Copy a task to Android by QR code | [Separate watch APK](docs/Android.md#install-on-a-watch) · Wear OS 3+ |
| [Browser](https://12kareem2323-png.github.io/aether-omni/guides.html#browser) | Export a note with its drawing | [Interactive demo](https://12kareem2323-png.github.io/aether-omni/#notebook) · No install |

**Your notes stay local.** Use exports and imports to move a notebook. Apple Watch queues captures for a paired iPhone. Wear OS sends a one-time copy by QR code. The browser demo saves personal pages in the current browser.

The guide uses real Mac and browser screens, Apple simulators and Android emulators. The foldable and watch examples show the layouts targeted for compatible Samsung devices. [See the device checks](docs/Android.md#what-was-tested).

## A notebook for class

Write in Markdown, sketch between paragraphs and follow links between notes. Aether opens a normal folder on your Mac. You can read the files in another editor and use the study tools offline.

[Mac and iPhone preview](docs/assets/screens/aether-0.12.0.jpg) · [Apple gallery](https://12kareem2323-png.github.io/aether-omni/#screens) · [Mac walkthrough with chapters](https://12kareem2323-png.github.io/aether-omni/#tutorial)

### Download the Mac preview

**0.12.0 · Build 41 · macOS 15 or later**

| Processor | Download | Check the file |
| --- | --- | --- |
| Apple silicon (M series) | [Mac app for Apple silicon](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-0.12.0-build-41-macOS-arm64.zip) | [SHA-256](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-0.12.0-build-41-macOS-arm64.zip.sha256) |
| Intel | [Mac app for Intel](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-0.12.0-build-41-macOS-x86_64.zip) | [SHA-256](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-0.12.0-build-41-macOS-x86_64.zip.sha256) |

Each ZIP includes local models for speech, note matching and study help. The preview has an ad hoc signature and hasn’t been notarised by Apple. Gatekeeper may block it. [Verify a download](docs/Mac-release.md#check-an-archive) or [build from source](docs/Mac-release.md).

### Download the Android preview

**0.12.0 · Signed APKs · [Installation guide](docs/Android.md) · [Checksums](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/SHA256SUMS.txt)**

| Device | Download | Pick this one for |
| --- | --- | --- |
| Phone, tablet or Z Fold · Android 8+ on 64-bit ARM | [Android APK](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/Aether-Omni-0.12.0-Android.apk) | Offline matching between notes, including related wording |
| Phone, tablet or foldable · Android 8+ | [Android Lite APK](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/Aether-Omni-0.12.0-Android-Lite.apk) | A smaller install, text search, shared words and backlinks |
| Galaxy Watch or another watch running Wear OS 3+ | [Wear OS APK](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/Aether-Omni-0.12.0-WearOS.apk) | Save a short note or task, then scan its QR code on Android |

Install one phone edition. Both let you write, tick tasks and draw between paragraphs. The watch installs separately using [ADB](docs/Android.md#install-on-a-watch). Each device stores its own copies. Use **Export note and drawings** to take a notebook back to your Mac.

<p align="center">
  <a href="docs/assets/screens/android-tablet.webp"><img src="docs/assets/screens/android-tablet.webp" width="52%" alt="Class notes on an Android tablet"></a>
  <a href="docs/assets/screens/android-fold.webp"><img src="docs/assets/screens/android-fold.webp" width="25%" alt="Unfolded notes view"></a>
  <a href="docs/assets/screens/android-phone.webp"><img src="docs/assets/screens/android-phone.webp" width="14%" alt="Beam Lab on Android"></a>
</p>

[Try the Android screen gallery](https://12kareem2323-png.github.io/aether-omni/#android) · [Wear OS screenshot](docs/assets/screens/android-wear.webp) · [What was tested](docs/Android.md#what-was-tested)

### What’s new in Blue Hour

[![Blue Hour on the Mac. A notebook, load diagram, working and a searchable Insert panel in one window.](docs/assets/screens/mac.webp)](https://12kareem2323-png.github.io/aether-omni/#screens)

- **Try a worked example.** Open [Beam Lab](https://12kareem2323-png.github.io/aether-omni/#beam) or choose **Help → Beam Lab** on Mac. Move the 120 N force to 0.5 m. The left support carries 90 N and the right carries 30 N. Keep the result in a note and draw your explanation. The website can also export the animation as a GIF.
- **Start with local notes.** Unzip [three linked Beam Lab notes](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Beam-Lab.zip), choose **Open Vault** and select the **Beam Lab** folder. Open *Balancing a beam*, then follow the example in *Moving the load*.
- **Change the feel of the notebook.** New notebooks use Blue Hour. Switch to [Sticker Book](docs/assets/screens/mac-sticker.webp) for light paper and bolder controls. Choose **Settings → Workspace → Reduce motion in Aether** or use the motion button at the top of the website.
- **Keep your place while resizing.** The writing area now takes its width from the space beside the inspector. This fixes a freeze when a note with drawings switched between the bottom toolbar and the side panel.
- **Check a source.** Compare related passages, open the original note and check a quote in context. [See the accuracy trials](docs/research/Trial-results.md) and [performance checks](docs/Performance.md).

### iPhone, iPad and Apple Watch

The companion apps are available as [Xcode source](docs/Mobile.md). The images below come from Simulator. On iPhone or iPad you can sketch inside a note, set a pen preset and tick off tasks. The Watch saves a note or task locally and shows how many items are waiting for delivery.

<p>
  <img src="docs/assets/screens/pad.webp" width="38%" alt="iPad showing the library beside a calculation">
  <img src="docs/assets/screens/phone.webp" width="25%" alt="iPhone note with a sketch and reactions">
  <img src="docs/assets/screens/watch-note.webp" width="19%" alt="Note saved on Watch">
</p>

[Mac notebook guide](apps/apple/Demo/README.md) · [Design decisions](docs/Notebook-design.md) · [Motion tools, setup and benchmarks](docs/Studio-motion.md) · [Release notes](https://github.com/12kareem2323-png/aether-omni/releases/tag/v0.12.0)

### Follow the physics lesson

[Start the exercise in your browser](https://12kareem2323-png.github.io/aether-omni/#practice). Mark the matching forces and write your prediction below the sketch. Open **Check your prediction** to compare it with the explanation. Only your own work goes into the download. Click **Resume practice** to revisit the exercise in this browser.

- **Save for Mac** packages the open note and its editable Velin drawings. In Aether Omni 0.12.0, choose **File → Import Notes and Files…** (⇧⌘I) and select the ZIP or the entire expanded folder. You can also drag it onto **All Notes**. If your browser supports sharing ZIP files, **Share ZIP…** opens the system picker. You can move arrows, change labels and add strokes. The import is a separate local copy.
- **Save note + drawings** keeps a Markdown page and SVG images for other apps. For a text-only note choose **Save .md**.

To practise offline, choose **Help → Aether in 60 Seconds…** on your Mac. Use Space to pause or continue. **Create practice note** gives you a fresh whiteboard. Use **Share tutorial → Copy chapter link** to send one of the seven steps. **Copy practice link** on the Mac and **Copy exercise link** on the website both send the public exercise. Your answer and drawing stay with you.

**Continue writing** starts a new paragraph below a checklist, quote or drawing. Undo the last text change to revise your answer. Undo again to remove the new paragraph.

To explore the full notebook from the film, follow these steps.

1. Download the [Physics Studio sample](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Physics-Studio.zip). Unzip it and use **Open Vault** to select the **Physics Studio** folder.
2. Open **Balanced forces** to see the finished sketch. Click **Why?** beside **Newton’s first law** to compare both passages.
3. For a fresh page, start **Quick Class**, type a sentence under **Key ideas**, then enter `/whiteboard` on its own line. Press Return and click the grid in the board toolbar to insert a diagram. Click below it to keep writing.

Jump to [the whiteboard](https://12kareem2323-png.github.io/aether-omni/?step=whiteboard#tutorial), [the link between two notes](https://12kareem2323-png.github.io/aether-omni/?step=auto-link#tutorial) or [the vault map](https://12kareem2323-png.github.io/aether-omni/?step=vault-map#tutorial). The website shows a closer view on phones. Use **Copy link** during playback to share the current step.

[Save the portrait video](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-60s-Feed.mp4) · [Save the full 1080p video](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-in-60-seconds.mp4) · [English captions](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Omni-in-60-seconds.srt)

The film was recorded in Aether Omni 0.11.0 using sample notes.

## macOS settings and connections

This build keeps the surrounding paragraphs in place while you type. Longer notes refresh their previews in the background. Choose **Settings → Workspace → Use lighter effects** to keep glass behind the top controls and simplify the large panels. Turn off **Keep glass on top bars** for solid surfaces. Move a single task by its six-dot handle, or move the entire list with **Arrange Blocks**. [See the Mac performance tests and what still needs work](docs/Performance.md).

The Intel preview also fixes a note history issue under Rosetta. If your Mac has an M-series chip, choose the Apple silicon download.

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
- `apps/apple` provides the Swift package and the Mac demo sources. [`apps/android/companion`](apps/android/companion) contains the Kotlin notebook, the adaptive Android app and the Wear OS app. Its parent directory checks the generated Kotlin SDK against JNA separately. `apps/windows` compiles and analyses the generated .NET bindings.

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
