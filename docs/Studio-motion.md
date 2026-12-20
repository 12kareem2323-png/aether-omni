# Motion in Aether Omni

## Five design questions

1. **Where should the interactions run?** Mac, iPhone and iPad use SwiftUI. Watch gets a small confirmation after capture. JavaScript stays on the website.
2. **Does the website need a server framework?** The existing HTML, CSS and JavaScript run on static hosting, including GitHub Pages. No React, SSR or remote animation code is required.
3. **What should the frame budget be?** Prioritise 120 Hz on ProMotion, about 8.33 ms per refresh. Measure stalls separately for moving a window, scrolling, typing and dragging.
4. **Which media should ship?** A local, optional worked example plus an on-demand GIF of the user's chosen beam position. No upload, account or hosted render queue.
5. **What happens with Reduce Motion?** Keep the range, arrow keys, calculations, note creation, drawing, export and explicit video controls. Omit automatic movement and offer direct stepping. Always give the result in text.

The native clients and the website share timing values. Each platform handles preferences, drawing and playback locally, so the lesson can still work when optional media is unavailable.

## Audit matrix

Scores rate the fit for this notebook. They do not measure rendering speed. CORE includes a reference pattern used without a runtime. FEATURE-SCOPED may mean a local experiment, as noted in its boundary. BUILD/CI-ONLY is a hard location rule. Of these three authoring tools, only Manim has been run for this release.

| # | Tool and source | Fit | Role | Runtime | Bundle and isolation strategy | Verdict |
|---|---|---|---|---|---|---|
| 1 | [Remotion](https://github.com/remotion-dev/remotion) | 5/10 | Programmatic walkthroughs | node/CLI | Keep the renderer in a separate media job. Its custom licence needs review. No install or client player. | BUILD/CI-ONLY |
| 2 | [Motion](https://github.com/motiondivision/motion) | 10/10 | Reveal the hero on entry and style change | browser | Load motion/mini after first paint. Cancel superseded animations. No React runtime. | CORE |
| 3 | [Anime.js](https://github.com/juliangarnier/anime) | 9/10 | Play a load across a beam | browser | Import on Play. Animate only the position, then solve the reactions. Use named animate from v5. | FEATURE-SCOPED |
| 4 | [Manim](https://github.com/ManimCommunity/manim) | 9/10 | Explain a moment calculation | python | Render with Cairo outside the app. Ship a short silent MP4, text cues and the worked example. | BUILD/CI-ONLY |
| 5 | [Motion Canvas](https://github.com/motion-canvas/motion-canvas) | 5/10 | Timeline for future product tours | node/CLI | Only the authoring workstation or a dedicated render job may use the editor. Defer until a second timeline is needed. | BUILD/CI-ONLY |
| 6 | [Lottie](https://github.com/airbnb/lottie-web) | 8/10 | Confirm a GIF is ready | browser | Fetch the light SVG player after export. Use a local checkmark once. A text message handles every result. | FEATURE-SCOPED |
| 7 | [Konva](https://github.com/konvajs/konva) | 7/10 | Drag and snap a load on a canvas | browser | Isolate in the lab. Keep the site's existing drawing format and native PencilKit and Velin editors. | FEATURE-SCOPED |
| 8 | [Two.js](https://github.com/jonobr1/two.js) | 5/10 | Draw a small force diagram in SVG | browser | Lab preview only. It duplicates the existing SVG renderer for this lesson. **DEFER / ISOLATE** | DEFER |
| 9 | [gifenc](https://github.com/mattdesl/gifenc) | 8/10 | Export a worked example as a GIF | worker | Launch a dedicated worker on request. Send a position only. Cap frames, dimensions and wall time. | FEATURE-SCOPED |
| 10 | [Shifty](https://github.com/jeremyckahn/shifty) | 4/10 | Compare an eased load slider | browser | Use in a disposable preview. A second tween scheduler brings no benefit to the note editor. **DEFER / ISOLATE** | DEFER |
| 11 | [Lume](https://github.com/lume/lume) | 3/10 | Rotate a beam in depth | browser | Local WebGL experiment only. Alpha, higher GPU cost and a transitive LGPL dependency. Keep the flat explanation available. **DEFER / ISOLATE** | DEFER |
| 12 | [TweenJS / tween.js](https://github.com/tweenjs/tween.js) | 4/10 | Compare a manually timed tween | browser | Do not install legacy CreateJS TweenJS. Test only the separate @tweenjs/tween.js in a disposable preview. **DEFER / ISOLATE** | DEFER |
| 13 | [Ola](https://github.com/franciscop/ola) | 5/10 | Smooth a secondary position cue | browser | Lab only. Never smooth the pen tip or delay an answer. Read interpolated values only during motion. **DEFER / ISOLATE** | DEFER |
| 14 | affinity | 1/10 | Unknown animation utility | node/CLI | Identity, runtime and licence remain unverified. Reserve a CLI review step only. Block installation and execution. **DEFER / ISOLATE** | DEFER |
| 15 | [UI Moments](https://github.com/guanmo-ai/ui-moments) | 9/10 | Stepped controls and check feedback | browser | Reference only. Recreate the interactions in SwiftUI and accessible HTML. No JS dependency. | CORE |

The CLI entry for affinity is a review location. No verified motion project, matching package, version or licence has been established for that name. Never install a package based only on its name. The [legacy CreateJS TweenJS](https://github.com/CreateJS/TweenJS) and [tween.js](https://github.com/tweenjs/tween.js) are separate. Only the latter has a pinned local test. Anime uses the [named animate API](https://animejs.com/documentation/animation/), verified against the production lock. Examples written for a default global `anime(...)` are incompatible with the code here.

## Try it

Open **Beam lab** on the Mac library or choose **Help → Beam Lab** with a vault open. On iPhone or iPad, use **Beam lab** in the library. On the webpage [jump to the beam](index.html#beam) over HTTP. Move the 120 N load to **0.5 m** on a simply supported 2 m beam. The example neglects beam weight. Taking moments about the left support gives 60 N·m. Dividing by 2 m gives 30 N on the right and subtracting from 120 N gives 90 N on the left.

Choose **Keep in a new note** on Apple devices or **Create a beam note** on the web. The exercise includes the position, diagram, equations and two tasks. On Mac the local Velin board has independent arrows and labels. On iPhone and iPad the drawing is editable with PencilKit. On the web, draw on the guide and keep typing underneath. Try the drawing filter. **Save animation** on the web encodes the chosen position in its own worker. An unsupported browser can still keep the diagram.

**Blue Hour** is the initial style, with a quiet alpine photograph, graphite paper and restrained cobalt actions. **Sticker Book** uses a loop of blue tubing, coloured shapes and black outlined controls. In the Mac settings, **Sidebar icons → Follow style** uses a quiet monochrome set in Blue Hour and coloured tools in Sticker Book. Existing style, paper, app appearance and icon choices take precedence. No personal notes, folder names, searches or sketches are required to try these interactions.

## Where the motion lives

- The [native theme, example and interaction model](../apps/apple/Demo/StudyStudio.swift) is shared by Mac, iPhone and iPad. `BeamBalance` stores an integer number of decimetres. The [web model](beam-study.js) uses the same 2–18 range. The 17 legal inputs are tested on both sides. Reaction forces and the working change together. Ink follows the pencil without numerical easing.
- [Mac board creation](../apps/apple/VelinBridge/LinkedBoardBeam.swift) and [iOS storage](../apps/apple/Companion) create new files. [Watch capture](../apps/apple/Companion/Watch/AetherWatchApp.swift) gives feedback after a local write. Phone delivery has its own state.
- [Initial appearance](studio-start.js) runs before paint. [Studio CSS](studio.css) adapts desktop and compact layouts. [Studio behaviour](studio.js) owns one trigger per feature and a single current playback token. An obsolete load cannot start after a direct edit. Page hiding, scrolling away or starting the manual video stops playback.
- [Production build](../tools/studio-motion/build.mjs) produces four local scripts and [licence notices](assets/motion/NOTICE.txt). Each entry checks its own dependency allowlist, licence and compressed size. The host owns focus, state and cleanup. Asynchronous effects never own the note.
- [Local comparison source](../tools/studio-motion/lab) lives behind a separate lock. It shows the whole matrix and loads one implementation per sandboxed frame. Keyboard Escape, a close button or a replaced preview destroys that frame. The preview posts no note data. The 3D preview uses one Three.js tree. The comparison remains local pending the Lume dependency and licence review.

## Adjust motion and colour

The site’s pause button remembers the choice across tabs. Mac has **Settings → Workspace → Reduce motion in Aether**. On iPhone and iPad, open **Library options → Watch, Siri & settings → Animations**. Watch has its own **Animations** switch. System Reduce Motion takes priority. Drawing, stepping through a lesson, exporting and manual playback remain available.

- **Speed.** Edit [timing.json](../tools/studio-motion/timing.json), then run `node tools/studio-motion/timing.mjs` from the root. Durations are milliseconds. A press takes 110 ms, a page change 185 ms and the confirmation 380 ms. Run with `--check` to spot any drift between [Swift](../apps/apple/Demo/StudioTiming.swift) and [JavaScript](motion-preference.js).
- **Intensity.** Lower `distance.magnet` from 4 to 2 to halve the pointer pull. Move `pressScale` towards 1 to reduce compression. Keep the real button fixed, including when switching tools in the middle of a stroke.
- **Colour.** Edit the two palettes in [studio.css](studio.css), the Apple [style definitions](../apps/apple/Demo/StudyStudio.swift) and the [Mac paper themes](../apps/apple/Demo/NoteTheme.swift). The notebook keeps the colour of its paper when the surrounding website changes. Check text contrast and the keyboard focus ring in each mode.
- **Feedback.** The [task list](note-tasks.js) projects Markdown markers into buttons and modifies one character in the editor. Test switching notes, an emoji before a checkbox, code fences, a late click after paste and a pending text composition. The pen chooser uses six fixed targets, with ink samples as the moving layer. The export [confirmation](../tools/studio-motion/src/confirm.js) uses a small local vector animation and a separate status message.

## Installation and working examples

Run commands from the repository root. Both Node locks have integrity entries. Restore the complete lock in each folder to match the tested examples. The static website already carries its four local enhancements, so ordinary visitors and native developers can skip these build steps.

```sh
cd tools/studio-motion
node timing.mjs --check
npm ci --ignore-scripts --no-audit --no-fund
npm run build
npm test
cd lab
npm ci --ignore-scripts --no-audit --no-fund
npm run build
cd ../../..
python3 scripts/preview_studio.py --open
```

For a local test go to [the beam lab](http://127.0.0.1:46440/#beam) and open `tools/studio-motion/lab/dist/index.html` separately in a browser. An HTTP origin enables the worker. No installation is needed for UI Moments. Its [original interactions](https://github.com/guanmo-ai/ui-moments) inform the stepped control, visible check and status text.

| Public adapter | Exact package | Compressed bytes¹ | Trigger and example |
|---|---|---:|---|
| [Surface](../tools/studio-motion/src/surface.js) | motion 15.0.3 | 3,765 | First visible hero and a style change near the top. Cancel on a second switch. |
| [Beam](../tools/studio-motion/src/beam.js) | animejs 5.1.0 | 14,591 | Play. Animate the single distance and recompute forces only when the step changes. |
| [Confirm](../tools/studio-motion/src/confirm.js) | lottie-web 5.13.0 light | 49,400 | After successful GIF creation with motion allowed. Play once, then destroy. |
| [Encode](../tools/studio-motion/src/encode-worker.js) | gifenc 1.0.3 | 5,329 | Save animation. One worker, one integer, 600 × 336 px, up to 32 frames and an 18 second timeout. |

¹ esbuild 0.28.2, Node zlib gzip level 9, independent script sizes. The files do not all download together. These numbers exclude HTML, static site scripts, styles, art, captions and video. Server transfer size depends on the hosting configuration.

### Run a small example

On the local website, paste each snippet into a browser console. Only the export snippet requests a download. These use the real host actions and lazy adapters. They keep the focus, cleanup and accessibility policies in [studio.js](studio.js).

```js
// Motion. Switch the look and reveal its headline.
window.scrollTo({top: 0, behavior: "instant"});
document.querySelector("#studio-toggle").click();
```

```js
// UI Moments pattern. Test the 0.5 m notch with or without motion.
const distance = document.querySelector("#load-distance");
distance.scrollIntoView({block: "center", behavior: "instant"});
distance.value = 5;
distance.dispatchEvent(new Event("input", {bubbles: true}));
console.log(distance.getAttribute("aria-valuetext"));
```

```js
// Anime.js. Use the actual play/pause state, with no extra animation clock.
const playButton = document.querySelector("#balance-play");
if (!playButton.hidden) playButton.click();
```

```js
// gifenc and Lottie. A ready download has a text link even without the checkmark.
const saveButton = document.querySelector("#beam-gif");
if (!saveButton.hidden) saveButton.click();
```

### Six isolated comparisons

In the local comparison page select **Previews only**. Each row below is a runnable adapter with the same input. Each button can also be activated with `document.querySelector('[data-engine="konva"]').click()` in the comparison page. Substitute the key in the first column. Each mount returns a direct-update path and a disposal method. The [sandbox](../tools/studio-motion/lab/sandbox.js) owns the slider and the readout.

| Key | Version in the private lock | KiB gzip | What to try and when to stop |
|---|---|---:|---|
| [konva](../tools/studio-motion/lab/konva.js) | konva 10.14.0 | 35.5 | Drag the load. The track ignores hits. Destroy the stage on exit. |
| [two](../tools/studio-motion/lab/two.js) | two.js 0.8.26 | 53.9 | Change the SVG diagram. Draw only after changes and release its resources. |
| [lume](../tools/studio-motion/lab/lume.js) | lume 0.3.0-alpha.46 | 307.2 | Rotate the 3D load. A missing WebGL context leaves the text calculation intact. Keep the private layer hosts and alpha-specific workaround here. |
| [ola](../tools/studio-motion/lab/ola.js) | ola 1.2.2 | 1.6 | Read interpolated positions only during a short visual update. Never delay the answer. |
| [shifty](../tools/studio-motion/lab/shifty.js) | shifty 3.0.9 | 6.3 | Interrupt a tween with a second input. Stop the prior tween before resetting. |
| [tween](../tools/studio-motion/lab/tween.js) | @tweenjs/tween.js 25.0.0 | 4.2 | Change direction mid-move and close with Escape. Cancel the frame loop. |

These sizes include the comparison harness in each isolated script. Shifty declares Node 22.18.0 exactly. The standalone lab also built on 24.20.0 with an engine warning. Use 22.18.0 for strict lab installs. The Lume test pins classy-solid 0.4.3 for a required export and uses one Three.js module tree. Keep the lab local. It is excluded from both delivery builds. Do not add its dependencies to the public lock.

## Film and CI

**Manim.** Use Python 3.13 on a render machine with Cairo, Pango, FFmpeg and ffprobe. The [scene](../tools/studio-motion/film/moments.py) uses the Cairo renderer. The [script](../tools/studio-motion/film/render.sh) expects a new destination outside the checkout. It verifies codec, size, pixel format, rate and frame count. Review support labels, the moving load and the units alongside [the caption file](assets/studio/moments.vtt) before replacing any media. The installed app has the short movie and on-screen written working. The web player additionally offers the VTT track.

```sh
out="$(mktemp -d)"
python3.13 -m venv "$out/film"
"$out/film/bin/python" -m pip install -r tools/studio-motion/film/requirements.txt
PYTHON="$out/film/bin/python" tools/studio-motion/film/render.sh "$out/review"
ffmpeg -v error -i "$out/review/moments.mp4" -map 0:v -f hash -hash sha256 -
```

The local verification render had 408 decoded frames, 1280 × 720 H.264 at 24 fps, 17 seconds long. Both copies produced decoded video SHA-256 `d10ec5dbe769440fb2db39dccbb2b0b0589a17b338db96b1e2c05beb18400c04`. Container metadata may differ. A different font installation or FFmpeg version can also change pixels. A movie frame rate is independent of display refresh.

**Remotion.** DEFER / ISOLATE. Review [the licence conditions](https://www.remotion.dev/docs/license) for the team and organisation before any use. The open-source-only policy excludes adding it to this project. A future approved render would use a separate Node job with a matched CLI and renderer, an explicit composition, synthetic notebook data and no credentials. Its only permitted output here would be a reviewed movie, caption track and poster.

**Motion Canvas.** DEFER / ISOLATE. A timeline authoring alternative for a longer tour. A separate locked editor workspace would own core, 2D and Vite plugin versions together. Render frames externally, encode a single movie, then inspect its duration, reading order and captions. No second implementation of the current example is needed.

**Website checks.** The [existing workflow](../.github/workflows/website.yml) rebuilds only the four public scripts in runner temp, compares the files and notices with the checked-in output and runs the [Node contracts](../tools/studio-motion/test/studio.test.mjs) and browser tests. No video rendering, lab installation or publishing runs in that job. The lab has its own test with explicit paths. A local command run does not prove a hosted CI run.

```sh
# With Playwright and its browser binaries in a local Python environment
python3 tests/web/microinteractions.py
python3 tests/web/gallery.py
python3 tests/web/gallery.py --browser webkit
python3 tests/web/studio_motion.py
python3 tests/web/studio_motion.py --browser webkit
python3 tests/web/motion_lab.py tools/studio-motion/lab/dist
python3 tests/web/motion_lab.py tools/studio-motion/lab/dist --browser webkit
```

Use a Chrome build with H.264 support for the video test. Set `PLAYWRIGHT_CHROMIUM_EXECUTABLE` to its path. If a platform lacks WebGL, the numerical fallback must still respond. The lab is intentionally separate from the site.

## Design references and acceptance tests

| Reference | Aether decision |
|---|---|
| [Refero Styles](https://styles.refero.design/) | Two distinct compositions based on the supplied Mercury and Slush references. Use the device fonts, matching the reading weight and hierarchy. |
| [React Bits](https://reactbits.dev/text-animations/split-text) | Group words by the line. One short stagger. Keep a readable heading and a stable accessibility tree. |
| [Scrolltide](https://www.scrolltide.co/) | Keep the existing pen linked to scroll position. Stop it when the page is hidden or motion is reduced. |
| [Landingfolio](https://www.landingfolio.com/inspiration/landing-page/saas) | Give the working notebook and lesson direct entry points above the walkthrough. |
| [Navbar Gallery](https://www.navbar.gallery/style/illustrative) | Keep the top bar clear over the artwork, then give it a legible background while scrolling. |
| [CTA Gallery](https://www.cta.gallery/categories/download) | Separate trying a note from downloading the Mac build. The web demo keeps its data locally. |

Three additional references informed the release. [The component roundup](https://x.com/iskunzhenbai/status/2134334444475715704) prompted a check of press areas and consistent control shapes. [The text motion roundup](https://x.com/awe0_io/status/2134542691224727647) informed the short headline reveal and moving numbers. [The typography and colour references](https://x.com/lucass0x/status/2134450593523527736) informed the comparison of the dark and light palettes. These are design references. The local assets, native controls and static Pages runtime stay independent of the galleries.

See [measured performance](Performance.md) for the test workload and the limits of a simulator measurement.

Follow [Apple's ProMotion guidance](https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays). The iPhone target opts in to higher refresh rates. The system selects the actual refresh rate. Direct manipulation takes priority over easing. Test on a physical ProMotion display with energy and thermal information recorded. Simulator success, CADisplayLink callback rate and user-visible presented frames are three different measurements. Watch haptics and Pencil latency likewise need hardware.

## Priority order

1. **Motion** handles the short headline reveal and style switch.
2. **UI Moments** informs the stepped input and completion feedback on all surfaces.
3. **Anime.js** moves a single physical quantity while preserving the equations.
4. **Manim** gives the student a replayable worked example.
5. **gifenc** makes that idea shareable from a browser without uploading private notes.
6. **Lottie** adds one optional completion check once the GIF exists.
7. **Konva** is the first candidate to revisit for a future drag-and-snap exercise. Keep it in the lab until it beats the existing board on a real task.

## Phased rollout

| Phase | What to release | Gate |
|---|---|---|
| 1 · Micro-interactions | Theme control, press feedback, stepper and local-save status | Existing choices survive. No colour-only cues. Test reduced motion, touch and keyboard. |
| 2 · Transitions | Header arrival, style changes, responsive panes and lesson play/pause | Preserve the cursor and current note during resizing. Stop when offscreen. Test with optional files missing. |
| 3 · Lessons and export | Reviewed Manim movie, stepped worked example, isolated GIF export and optional completion mark | Compare all 17 positions, decode media, check memory and frame timing. Keep the six comparison engines local and unverified packages blocked. |
