# Aether on iPhone, iPad and Apple Watch

**0.12.0 · Build 41** is available as source. These previews were captured in Simulator. The two ZIPs on the release page that contain apps are for the Mac.

<p>
  <img src="assets/screens/quick-class.webp" width="23%" alt="The library in Blue Hour">
  <img src="assets/screens/lab.webp" width="23%" alt="Working through the beam example">
  <img src="assets/screens/phone.webp" width="23%" alt="A calculation in a new note">
  <img src="assets/screens/pens.webp" width="23%" alt="Six pen presets on iPhone">
</p>

**Follow a tutorial** · [iPhone](https://12kareem2323-png.github.io/aether-omni/guides.html#iphone) · [iPad](https://12kareem2323-png.github.io/aether-omni/guides.html#ipad) · [Apple Watch](https://12kareem2323-png.github.io/aether-omni/guides.html#apple-watch) · [All devices](Device-guides.md)

### Run the companion

Keep the whole checkout together. For on-device topic matching, run `python3 scripts/stage_mobile_model.py` from the repository root before the first build. You can also try writing, drawing and search without that download.

Open [Aether.xcodeproj](../apps/apple/Companion/Aether.xcodeproj) in Xcode. Select **Aether** and an iPhone or iPad Simulator. Select **AetherWatch** and a Watch Simulator for the wrist app. The project targets iOS and iPadOS 18 and watchOS 11 or later. Keep the project beside the Demo folder. They share the Quick Class template and the sentence encoder.

## Make a beam note

1. Open **Notes**. The library shows **Blue Hour** on a new install. Tap **Sticker Book** to switch the style. Tap **Blue Hour** to go back.
2. Select **Beam lab**. Move the load between 0.2 m and 1.8 m. At 1.8 m the left support carries 12 N and the right carries 108 N. Use **Centre** to compare with 60 N on each side. The beam weighs nothing in this example.
3. Tap **See the calculation** or **Watch the 0.5 m example**. **Play** demonstrates moving the load. With Reduce Motion on, moving the slider works directly.
4. Tap **Keep in a new note** to save your calculation with the drawing. Continue writing, then find the page with the **Drawings** filter. On iPad the drawing can stay open while you narrow the library.
5. On Watch, save a note or task. The confirmation describes the local save. Check the delivery queue before relying on a copy on the phone.

See [the motion and accessibility guide](Studio-motion.md) for the calculation, offline film and source files.

<a href="assets/screens/pad.webp"><img src="assets/screens/pad.webp" width="420" alt="The beam calculation beside its notebook on iPad"></a>

## Try a worked example

In the library choose **… → Try a practice note**. On an empty device you can also choose it on the welcome screen. Aether creates a local copy of *Balancing a beam*. The thirteen strokes, two checkboxes and worked solution are editable. Run the command again to start a separate copy.

Choose **Edit drawing**. Pinch to zoom, move the paper with two fingers, or use **Fit drawing** at the top to bring the whole diagram back into view. Trying these controls leaves the original ink and paper intact. Use the pen, highlighter, lasso, eraser, ruler, undo and redo to mark your copy. Select the paper control to change the background and stroke width.

If another window or Files changes either the ink or its preview, **Keep both** puts your drawing in a separate note called *Recovered drawing*. The other version stays with the original note. **Keep editing** leaves the sketch open. A plain Markdown export alone cannot carry editable ink.

## Try one class

1. In the library, open **… → Quick Class**, enter a title such as *Beam deflection* and tap **Start**. On iPad, keep the library open to switch between notes.
2. Under **Key ideas**, write a sentence, then type `/whiteboard` on its own line and press Return. Draw the beam and label the supports. Choose paper and pen settings, then **Insert**. Continue typing underneath. Tap the sketch to edit it again.
3. Under **Next actions**, add `/task` and write *Compare the two loads*. Press Return for another item. Open **Tasks in this note** to jump back to it or tick it off. A tick changes the original Markdown.
4. In the library, search for *supports* if you typed that word. Search uses the page text, including text after the preview. Use **Find in note** to move between occurrences. Writing inside a sketch is an image and strokes.
5. Swipe a spare note to delete it, then restore it from **Recently deleted**. If a file changes while you are writing, use **Keep a copy** to preserve your version.

**Library options → Watch, Siri & settings** has separate controls for spelling, correction, inline predictions, list continuation and slash commands. Predictions use the device keyboard and depend on its language and settings. Turn off slash commands to type examples literally. Commands include `/date`, `/heading`, `/list`, `/numbered`, `/quote` and `/divider`.

## Follow an idea

Finish typing and tap **Connections** beside the saved status, or use **… → Connections**. Tap a suggested passage to read its full note. The return arrow leads back to where you started. The link button inserts a Markdown reference into the current note. To choose a page while typing, enter `/link` on its own line and press Return. Choose the page, then keep writing below it. Cancelling leaves your text alone.

**Linked notes** shows the direction of links written in Markdown, including `[[Page|label]]` and `[[Page#Heading]]`. The mobile library is flat. If two titles are identical, give one a unique title before inserting a link. The page list ignores examples inside front matter, fenced code, inline code and comments. The preview can skip extremely long lines or large lists of references. A warning appears in that case.

**Related ideas** uses the same MiniLM sentence encoder as the Mac. It compares up to three passages near the beginning of each page, 48 other notes at a time. Tap **Check more notes** to extend the comparison. Similarity is useful for finding a source. Check the actual words, directions and measurements. No passage is summarised, saved as a link or sent to a server by the model. To exclude a page from recommendations, put `private: true` or `ai: off` in its YAML front matter. You can turn suggestions off in **Connections → …**. Explicit links still work.

The prepared Xcode project includes the model under `TopicModel` on the phone and iPad. For a source checkout, run `python3 scripts/stage_mobile_model.py` at the repository root before building to include the model. It checks the same pinned weights and vocabulary as the Mac app. Without that preparation a checkout can still be built, searched and linked manually.

## Capture a thought from your wrist

<p>
  <img src="assets/screens/watch-note.webp" width="184" alt="A note saved on the Watch">
  <img src="assets/screens/watch-task.webp" width="184" alt="A task saved on the Watch">
</p>

On the paired iPhone, open Aether after first unlocking it. On Apple Watch, choose **Take a note** or **Add task**. Enter text by voice or keyboard, check it and save. While disconnected, the watch keeps the entry pending until the phone confirms receipt. Open both apps and use **Sync now** on the iPhone to retry.

For something that needs a decision, open **… → Review drafts → New draft**, type your note or task and tap **Queue**. You can also choose **Review first** in **Quick task** on iPhone. Check the draft in **Review** on Watch or **Review drafts** on iPhone. Approve once. **Later** leaves it for another time. **Withdraw** on the phone cancels it. Only the captures and selected drafts travel between the pair. On iPad, review stays local.

Try “Take a note in Aether” or “Add a task in Aether” in Siri. On iPhone and iPad you can also say “Draft a task in Aether”. Answer the prompt and confirm. These actions are also available in Shortcuts. The device needs to be unlocked when required by the system.

## Move a drawing to the Mac

Select **Share with drawings** and transfer the ZIP by AirDrop or Files. In the Mac preview choose **File → Import Notes and Files…** and select the ZIP. Open the page, then click **Make editable whiteboard** below the drawing. The new Velin board sits beneath the original image and before the following paragraph. The original PNG and PencilKit drawing stay in the import. Some pen textures can look different after conversion. Edit the new board independently.

For another iPhone or iPad, expand the ZIP in Files. Choose **… → Import note folder** and select the folder containing one Markdown page and its `_assets` folder. For a single text-only file, choose **Import a copy**. Mobile editing accepts UTF-8 pages up to 8 MiB. **Share Markdown only** omits drawing data. Save the complete package if you need to edit the strokes later.

These transfers create local copies. Changes made on one device do not silently replace an existing note on another. The Watch companion exchanges small captures with its paired iPhone. The Mac vault, iPad library and iPhone library are separate.

## Before using a physical pair

Choose your development team for both app targets in Xcode, keep the companion bundle identifiers matched, and install on the paired devices. Verify one spoken phrase, cancel a second, approve a draft with the phone locked, then test an offline note by reconnecting. Open the phone and check for exactly one copy. Finally, import a drawing on the Mac and reopen it after an edit.

The UI tests use disposable notes. System intent tests supply text in software. The paired test helper in [paired_capture.py](../tests/mac/paired_capture.py) also supports a debug relay to exercise delivery and receipt logic in a simulator. A relay pass does not establish that the physical radio link, dictation or Apple Pencil pressure works. See [Apple’s WatchConnectivity testing note](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo%28_%3A%29) before interpreting a simulator result.
