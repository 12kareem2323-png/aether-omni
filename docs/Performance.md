# Performance in Aether Omni 0.12.0

The Mac preview keeps glass behind the top controls, while **Settings → Workspace → Use lighter effects** reduces work on the larger panels. Turn off **Keep glass on top bars** for solid surfaces. **Reduce motion in Aether** is separate. It keeps the tools and the diagram calculation available.

## What the tests measure

Build 41 was checked on an M4 Mac with 16 GB of unified memory, running macOS 27.3. The [window driver](../tests/mac/FrameProbe.swift) uses an isolated folder of sample notes. It never opens a personal vault. It builds the real SwiftUI workspace against the same Swift bindings and frameworks as the app. The driver asks the display link for up to 120 callbacks per second. That gives an 8.33 ms budget on a 120 Hz screen.

A callback records a chance for the app to draw. The test cannot count frames actually presented by the compositor or measure motion-to-photon latency. The CPU reading covers all threads in the driver process, with 100% representing one busy core. It excludes WindowServer and GPU work.

## Where the time goes

The display test uses 120 temporary notes and a long page with 360 content blocks, three embedded boards, the Blue Hour theme and glass on the top bars. It first measures a stationary window, then scrolling, repeated resizing and editing. It ends by checking movement to another paragraph and saving the result.

## A resize that could freeze the editor

With a drawing open, changing the width from 983 to 984 points could move Page Tools from the bottom bar to the inspector and stall the editor. The outer pane reported one size, but the scroll view kept proposing six different widths to the same text. The instrumented reproduction did not finish within 60 seconds. [WritingDesk](../apps/apple/Demo/WritingDesk.swift) now measures the page outside the scroll view and passes one column width to [MarkdownPage](../apps/apple/Demo/MarkdownPage.swift).

The optimised driver made 178 size changes in Blue Hour and another 178 in Sticker Book with motion reduced. Both runs kept the same editor, text and selection with three embedded drawings. Tab completion, undo, redo and saving passed. The driver checks the time to resize plus the delay beyond a 170 ms settling interval. It fails a step at one second. That is a hang check, far above a frame budget. A loaded run reached 990 ms on its first wide resize while other work was running. Large jumps and cold panel creation still need improvement.

## Local models

On Apple silicon the semantic search test encoded 1,536 synthetic passages in 9.06 seconds. A second session reopened its cache without loading the model and found the same passage in 36.4 ms. The test also checks exclusions, tie ordering and a change to the source text. These are two different paths through one controlled example. Results on a new folder depend on how much needs indexing.

An overlapping local tutor and speech fixture sampled 1,027,227,648 bytes (about 980 MiB) for the test client and worker processes together. Sampling can miss short peaks. This measurement cannot guarantee a memory ceiling on arbitrary notebooks. The [voice test](../apps/apple/Demo/Tests/VoiceConcurrentCheck.swift) uses recorded input. Microphone permissions and a two-hour recording on a particular device need a separate check.

## Reproduce the checks

Use a [matching local Mac build](Mac-release.md) and the generated bindings from the same checkout. These examples are for an Apple silicon Mac. Keep the test window visible and leave your keyboard and pointer alone during each run.

```sh
app="/absolute/path/to/Aether Omni.app"
export AETHER_PROBE_DIR="$(mktemp -d)"
AETHER_PROBE_BUILD_ONLY=1 AETHER_PROBE_WORKLOADS=1 \
  bash scripts/benchmark_mac_notes.sh "$app"
export AETHER_PROBE_DARK=1 AETHER_PROBE_GLASS=top AETHER_PROBE_TITLEBAR=1
export AETHER_PROBE_STYLE="Blue Hour" AETHER_PROBE_MEDIA=1
AETHER_PROBE_FRONT=1 AETHER_PROBE_HZ=120 \
  /usr/bin/time -l "$AETHER_PROBE_DIR/FrameProbe"
AETHER_PROBE_EDIT=1 AETHER_PROBE_PANELS=1 AETHER_PROBE_SWEEP=1 \
  AETHER_PROBE_TRACE=1 AETHER_PROBE_RETURNS=8 "$AETHER_PROBE_DIR/FrameProbe"
bash scripts/test_mac_notes.sh "$app"
```

For the light theme, set `AETHER_PROBE_STYLE="Sticker Book"` and `AETHER_PROBE_DARK=0`. Add `AETHER_PROBE_CALM=1` to check reduced motion. Keep failures, visibility and the exact workload with each result. Use a physical Intel Mac to measure Intel performance. Running the x86_64 build through Rosetta only checks compatibility.

See the [motion and accessibility guide](Studio-motion.md), [local study trials](research/Trial-results.md) and [mobile test guide](Mobile.md).
