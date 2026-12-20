// Published documentation and the private, filterable lab share this list.
// Scores measure usefulness to Aether, not general library quality or FPS.
export const tools = [
  ["Remotion", "Video", "node/CLI", "BUILD/CI-ONLY", 5, "remotion-dev/remotion",
    "Programmatic walkthroughs", "Keep the renderer in a separate media job. Its custom licence needs review. No install or client player.", null, "4.0.550 · review only"],
  ["Motion", "Navigation", "browser", "CORE", 10, "motiondivision/motion",
    "Reveal the hero on entry and style change", "Load motion/mini after first paint. Cancel superseded animations. No React runtime.", null, "motion"],
  ["Anime.js", "Lesson", "browser", "FEATURE-SCOPED", 9, "juliangarnier/anime",
    "Play a load across a beam", "Import on Play. Animate only the position, then solve the reactions. Use named animate from v5.", null, "animejs"],
  ["Manim", "Video", "python", "BUILD/CI-ONLY", 9, "ManimCommunity/manim",
    "Explain a moment calculation", "Render with Cairo outside the app. Ship a short silent MP4, text cues and the worked example.", null, "0.22.1 · offline"],
  ["Motion Canvas", "Video", "node/CLI", "BUILD/CI-ONLY", 5, "motion-canvas/motion-canvas",
    "Timeline for future product tours", "Only the authoring workstation or a dedicated render job may use the editor. Defer until a second timeline is needed.", null, "3.17.2 · review only"],
  ["Lottie", "Feedback", "browser", "FEATURE-SCOPED", 8, "airbnb/lottie-web",
    "Confirm a GIF is ready", "Fetch the light SVG player after export. Use a local checkmark once. A text message handles every result.", null, "lottie-web"],
  ["Konva", "Canvas", "browser", "FEATURE-SCOPED", 7, "konvajs/konva",
    "Drag and snap a load on a canvas", "Isolate in the lab. Keep the site's existing drawing format and native PencilKit and Velin editors.", "konva", "konva"],
  ["Two.js", "Canvas", "browser", "DEFER", 5, "jonobr1/two.js",
    "Draw a small force diagram in SVG", "Lab preview only. It duplicates the existing SVG renderer for this lesson.", "two", "two.js"],
  ["gifenc", "Export", "worker", "FEATURE-SCOPED", 8, "mattdesl/gifenc",
    "Export a worked example as a GIF", "Launch a dedicated worker on request. Send a position only. Cap frames, dimensions and wall time.", null, "gifenc"],
  ["Shifty", "Interpolation", "browser", "DEFER", 4, "jeremyckahn/shifty",
    "Compare an eased load slider", "Use in a disposable preview. A second tween scheduler brings no benefit to the note editor.", "shifty", "shifty"],
  ["Lume", "3D", "browser", "DEFER", 3, "lume/lume",
    "Rotate a beam in depth", "Local WebGL experiment only. Alpha, higher GPU cost and a transitive LGPL dependency. Keep the flat explanation available.", "lume", "lume"],
  ["TweenJS / tween.js", "Interpolation", "browser", "DEFER", 4, "tweenjs/tween.js",
    "Compare a manually timed tween", "Do not install legacy CreateJS TweenJS. Test only the separate @tweenjs/tween.js in a disposable preview.", "tween", "@tweenjs/tween.js"],
  ["Ola", "Interpolation", "browser", "DEFER", 5, "franciscop/ola",
    "Smooth a secondary position cue", "Lab only. Never smooth the pen tip or delay an answer. Read interpolated values only during motion.", "ola", "ola"],
  ["affinity", "Unverified", "node/CLI", "DEFER", 1, null,
    "Unknown animation utility", "Identity, runtime and licence remain unverified. Reserve a CLI review step only. Block installation and execution.", null, "Unverified"],
  ["UI Moments", "Feedback", "browser", "CORE", 9, "guanmo-ai/ui-moments",
    "Stepped controls and check feedback", "Reference only. Recreate the interactions in SwiftUI and accessible HTML. No JS dependency.", null, "Design reference"]
].map(([name, group, runtime, verdict, score, repo, role, boundary, adapter, dependency], i) => ({
  id:i+1, name, group, runtime, verdict, score, repo, role, boundary, adapter, dependency
}));
