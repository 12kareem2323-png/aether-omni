# Aether Omni for Android and Wear OS

[Download version 0.12.0 on GitHub](https://github.com/12kareem2323-png/aether-omni/releases/tag/android-v0.12.0) · [Source and build instructions](../apps/android/companion/) · [See the screens](https://12kareem2323-png.github.io/aether-omni/#android)

**Follow a tutorial** · [Phone](https://12kareem2323-png.github.io/aether-omni/guides.html#android-phone) · [Tablet](https://12kareem2323-png.github.io/aether-omni/guides.html#android-tablet) · [Galaxy Z Fold](https://12kareem2323-png.github.io/aether-omni/guides.html#galaxy-fold) · [Galaxy Watch and Wear OS](https://12kareem2323-png.github.io/aether-omni/guides.html#wear-os) · [All devices](Device-guides.md)

## Choose a download

| Device | Signed installer | What you get |
| --- | --- | --- |
| Modern 64-bit ARM phone, tablet or Galaxy Z Fold running Android 8 or later | [Android APK](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/Aether-Omni-0.12.0-Android.apk) | The notebook, drawings, tasks, Beam Lab and offline matching by meaning |
| Android 8 or later, including 32-bit ARM, 64-bit ARM, x86 and x86-64 | [Android Lite APK](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/Aether-Omni-0.12.0-Android-Lite.apk) | The same notebook, with links and shared words for connections. No model to load |
| A watch running Wear OS 3 or later | [Wear OS APK](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/Aether-Omni-0.12.0-WearOS.apk) | A standalone notebook for short notes and tasks, a capture tile and a QR transfer to Android |

These are early builds distributed on GitHub. The two phone APKs share an application ID and signing certificate. Pick one. To switch, export your notes, then install the other as an update. **Uninstalling or clearing app data removes the local notebook.** The watch has its own storage. Copy important entries across before changing devices.

## Install on a phone, tablet or foldable

1. Open the correct APK from Downloads. Check that it came from the [release above](https://github.com/12kareem2323-png/aether-omni/releases/tag/android-v0.12.0).
2. If Android asks for permission to install from your browser or file manager, allow it for that source while you install, then turn that permission back off. Keep device protection enabled. If a school policy blocks sideloading, use the [browser notebook](https://12kareem2323-png.github.io/aether-omni/#notebook).
3. Open **Aether Omni** and choose **New note**, or try the sample below. You can long-press the app icon for shortcuts. For quick capture, add the **Quick capture** widget from the home screen.

The standard app targets Android devices with the `arm64-v8a` ABI. If the device reports an incompatible CPU, choose Lite. The interface uses the available window and any hinge information supplied by [Android WindowManager](https://developer.android.com/develop/ui/compose/layouts/adaptive/foldables/make-your-app-fold-aware). On a narrow cover screen, open one page at a time. On a wide screen the list stays beside the editor. Try rotating a half-open device into tabletop mode. Controls move away from the fold where the system reports it.

On supported devices, choose **Library menu → Appearance** for the optional [default notes app](https://developer.android.com/develop/ui/views/touch-and-input/stylus-input/create-a-note-taking-app) setting. Android and the device manufacturer determine which shortcuts trigger it. The capture window starts blank. Unlock your device first and tap **Save** to keep the new page. To draw with a compatible S Pen while ignoring touch strokes, select the pen-only option in a drawing.

## Try a class note

1. Download the [Beam Lab ZIP](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Beam-Lab.zip). Keep it zipped. In Aether choose **Library menu → Import Markdown or ZIP** and select the file. The three notes sit inside **Beam Lab/Mechanics**.
2. Open **Balancing a beam**. Tap **Connections** to find **Moving the load**. Follow it and look at the two support reactions.
3. Return to the notebook and tap **Beam Lab**. Move the 120 N load to 0.5 m on the 2 m beam. For this simply supported beam with no self-weight, the left reaction is 90 N and the right one is 30 N. Tap **Keep in a new note**.
4. Tap **Edit drawing** to annotate the result. Or type `/whiteboard` on its own line, accept the command and sketch a different case. Continue writing below the drawing. Add a task with `/task`. The Tasks filter collects checkboxes and lets you tick them off.
5. Tap the book icon to read. Tap a linked page to follow it, then go back to the original note. You can tick checkboxes in this view. Tap the pencil to see the source again.
6. Open the page menu and choose **Move to folder**. Give it a class name, for example `Engineering/Mechanics`. Choose **Folders** from the library menu to return to that class. **Appearance** switches between Blue Hour and Sticker Book and lets you turn motion off.

### Find a related idea

Both phone builds understand `[[Note title]]` links and show matching words and backlinks. In the standard ARM64 build, open **Connections → Find related ideas**. Compare the actual passages and choose **Open** or **Add link**. The app never writes a suggested connection without that tap.

The [MiniLM model](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2) runs on the device when requested. It compares short English passages with up to 48 recently modified eligible notes and returns up to five suggestions. It can find two descriptions of the same subject even when the wording differs. A subject match does not prove the answer is in that page. Read the excerpt first. Add `private: true` or `ai: off` to the page’s YAML frontmatter to exclude it from this comparison. This setting does not hide the page from normal search, links or export.

## Install on a watch

Check the system version on the watch itself. [Samsung Galaxy watches running Wear OS](https://developer.samsung.com/galaxy-watch) and other Wear OS 3+ watches are the target. Older Tizen watches, fitness bands and watches with a different operating system cannot run this APK. Installing the phone APK does not install the watch app.

For the GitHub preview, use Google's [Android SDK Platform Tools](https://developer.android.com/tools/releases/platform-tools) on a computer and follow the [Wear OS debugging guide](https://developer.android.com/training/wearables/get-started/debugging). Use a trusted local Wi-Fi network, enable developer options and wireless debugging temporarily on your watch, then choose the pairing-code option if shown. Use the IP and ports **shown by your watch**. The pairing and connection ports may differ.

```sh
# Run from the folder containing the Wear OS download.
# Replace WATCH_IP, PAIR_PORT and CONNECT_PORT with values on the watch.
adb pair WATCH_IP:PAIR_PORT
adb connect WATCH_IP:CONNECT_PORT
adb devices
# Replace WATCH_SERIAL with the watch entry from the list.
adb -s WATCH_SERIAL install -r Aether-Omni-0.12.0-WearOS.apk
adb disconnect WATCH_IP:CONNECT_PORT
```

Enter the temporary code only at the local prompt. Skip `adb pair` if your watch uses an authorisation prompt instead. Turn wireless debugging off afterwards. Open **Aether Omni** on the watch. Add its tile from the watch tile picker for one-tap capture.

### Get a task from the watch into a note

1. On the watch choose **Add task** or **Take a note**. Type or use the watch’s voice input if available. Review the text, then tap **Save**. Each entry can be up to 500 characters.
2. Open the saved entry and choose **Show QR**. Keep the display private. The QR contains readable text.
3. On Android tap **Receive from watch → Scan watch**, or **Choose QR image** if you saved a screenshot. For longer entries, tap the watch code to advance through the parts.
4. Read the preview and choose **Add to notebook**. The phone recognises a repeated transfer. Aether uses the first line of your entry for a linkable title and numbers duplicates. This copies the entry once. Checking a task off on one device later does not change the other copy.

## Where your notes live

[Privacy policy for Android and Wear OS](https://12kareem2323-png.github.io/aether-omni/android-privacy.html)

Notes are UTF-8 Markdown files inside private app storage. The app keeps a separate local copy of imports. Each APK ships without the Android Internet permission. Scanning requests optional camera access. The system keyboard, voice service or file provider you choose may have their own network and privacy settings.

Use **Export note and drawings** to keep the linked assets, or **Export text only (.md)** for a single text file. **Export active notes** and **Export this folder** write ZIPs. Check your export before removing anything. Aether reads up to 64 Markdown pages, 320 entries and 24 MiB of uncompressed data per import. Individual limits are 512 KiB of text, 4 MiB per editable board and 8 MiB per other asset. For larger collections, export smaller class folders. Only supported linked assets travel with the notes. Keep the original archive for other files.

To use a notebook on a Mac, unzip to a new folder and open the folder in Aether. Preserve the adjacent `_assets` directories. Android draws into `.engboard` files and shows a preview for supported PNG images with Apple drawing sidecars. It cannot edit PencilKit strokes. These are manual exchanges. This preview has no live vault sync, Mac lecture recording pipeline or desktop plug-in runtime.

## Verify a download

Compare the APK against [SHA256SUMS.txt](https://github.com/12kareem2323-png/aether-omni/releases/download/android-v0.12.0/SHA256SUMS.txt). For example, on a Mac run `shasum -a 256 Aether-Omni-0.12.0-Android.apk`. The expected signing certificate SHA-256 for all three builds is

```text
7E:AE:81:71:12:4E:D2:90:75:64:36:3E:8D:F6:DF:19:88:62:4B:0D:9B:57:B7:07:11:B0:BF:B6:98:25:DF:59
```

Android SDK Build Tools can show the signing certificate using `apksigner verify --print-certs FILE.apk`. See [the full checks](../apps/android/companion/verify_apk.py) for how to inspect the manifest and packaged model.

## What was tested

These are screenshots of the Kotlin app running in Android Emulator. The tests used synthetic notes and the public Beam Lab ZIP. Physical devices still need checking.

<p align="center">
  <a href="assets/screens/android-cover.webp"><img src="assets/screens/android-cover.webp" width="14%" alt="Cover screen with the page open"></a>
  <a href="assets/screens/android-fold.webp"><img src="assets/screens/android-fold.webp" width="28%" alt="Unfolded screen with the list next to the same page"></a>
  <a href="assets/screens/android-tabletop.webp"><img src="assets/screens/android-tabletop.webp" width="44%" alt="Half-open device in tabletop mode"></a>
</p>

| Check | Result |
| --- | --- |
| Notebook logic | 31 JVM tests passed. They cover Markdown and Unicode, task positions, folders, links, drawing files, QR validation, repeated transfers and recovery on reopening. |
| Phone | 12 device tests passed in the ARM64 build on an Android 16 emulator. They include sharing, draft rotation, keyboard and ink editing, reading, linked pages, tasks, home widget actions, theme switching, motion controls and offline matching. |
| Android 8 | All 10 Lite device tests passed on API 26. The signed Lite update reopened the existing notebook. |
| Tablet | Android 17 tablet testing covered the split view, resizing, the real model, importing the sample ZIP and completing a task with the list visible. |
| Foldable | All 12 device tests passed. A book-style emulator reported open, closed and half-open hinge states. The cover-sized window was set to 884 × 2208 pixels. The same note and drawing stayed open. A task added using the lower panel remained after unfolding. |
| Watch | The capture test passed on Wear OS 3 (API 30) and two sizes of API 36 round watches. An entry was typed using the small round emulator’s keyboard, reviewed and saved. The Android emulator’s camera received a simulated image of the resulting QR code. The task arrived with the same text. A repeat scan was recognised. The large round emulator also exercised the quick-capture tile. |
| File exchange | Android read the Mac example ZIP. The Swift board reader opened an Android-exported drawing with four marks and produced an image. |
| Packages | The three signed APKs passed certificate, version, permission, integrity, ABI and 16 KiB alignment checks. The optional model and runtime notices were checked in the standard ARM64 package. |

The [device trial](../apps/android/companion/phone/src/topicTests/kotlin/io/github/kareem2323/aetheromni/TopicTrial.kt) ranked the intended page first for **30 of 36** reworded prompts in the [sample](../tests/trials/study-cases.json) and [holdout](../tests/trials/study-holdout.json) sets. It gave zero suggestions on 20 unrelated prompts, but all eight questions about a related topic with a missing fact still returned a related passage. This measures retrieval on these examples only. Check each suggested excerpt before you use it as evidence.

### Try it on your hardware

- Move between the cover and main display while editing and while drawing. Check that the cursor, drawing and selected note survive. Window sizes, physical hinges, hands on the screen and S Pen input need testing on a real foldable.
- Check passwords and personal information before sharing a screenshot. Test the QR scan with a short sample first. Real camera focus, voice entry, physical watch buttons, battery life and sustained performance have not been measured on retail devices.
- [Report a problem](https://github.com/12kareem2323-png/aether-omni/issues) with the device, Android or Wear OS version, edition, and the last few actions. Leave out private notes and QR images.
