// One preference for the vista, reading transitions, pen and spring demos.
// The website can quiet motion, never override a system request to reduce it.
const deskMotion = (() => {
  // begin shared timing
  // Generated from tools/studio-motion/timing.json with node timing.mjs.
  const timing = Object.freeze({
    durations: Object.freeze({"press":110,"settle":220,"page":185,"confirm":380,"count":145,"reveal":340,"stagger":45,"step":160}),
    ease: Object.freeze([0.18,0.77,0.24,1]),
    spring: Object.freeze({"bounce":0.09}),
    distance: Object.freeze({"magnet":4,"pageLift":6,"countLift":5,"reach":11}),
    pressScale: 0.972,
  });
  // end shared timing
  const root = document.documentElement;
  for (const [key,ms] of Object.entries(timing.durations)) root.style.setProperty("--tempo-"+key,ms+"ms");
  root.style.setProperty("--tempo-ease","cubic-bezier(" + timing.ease.join(",") + ")");
  root.style.setProperty("--tempo-press-scale", timing.pressScale);
  const system = matchMedia("(prefers-reduced-motion: reduce)");
  const screen = matchMedia("screen");
  const toggle = document.querySelector(".quiet-toggle");
  const storageKey = "aether-motion";
  // Read the native queries once, then use the change events. A scroll
  // callback can run before Chromium delivers a pending media change.
  // Every consumer must see the same state as the toggle and the page.
  let systemQuiet = system.matches;
  let onScreen = screen.matches;
  let quiet = false;
  try { quiet = localStorage.getItem(storageKey) === "quiet"; } catch { /* Tab only. */ }
  class Setting extends EventTarget {
    constructor(reduced) { super(); this.reduced = reduced; }
    get matches() { return this.reduced === (systemQuiet || quiet || !onScreen); }
  }
  const allow = new Setting(false), reduce = new Setting(true);
  function refresh() {
    document.documentElement.toggleAttribute("data-quiet", reduce.matches);
    toggle.hidden = systemQuiet;
    toggle.title = quiet ? "Resume animations" : "Reduce motion";
    toggle.setAttribute("aria-pressed", String(reduce.matches));
    for (const control of [allow,reduce]) control.dispatchEvent(new Event("change"));
    if (reduce.matches) {
      for (const a of document.getAnimations?.() || []) {
        if (a.effect?.getTiming().iterations !== Infinity) a.cancel();
      }
    }
  }
  toggle.addEventListener("click", () => {
    quiet = !quiet;
    try { localStorage.setItem(storageKey, quiet ? "quiet" : "normal"); } catch { /* Tab only. */ }
    refresh();
  });
  system.addEventListener("change", event => {
    systemQuiet = event.matches;
    refresh();
  });
  screen.addEventListener("change", event => {
    onScreen = event.matches;
    refresh();
  });
  window.addEventListener("storage", event => {
    if (event.key !== storageKey && event.key !== null) return;
    const next = event.key !== null && event.newValue === "quiet";
    if (quiet !== next) { quiet = next; refresh(); }
  });
  const ease = "cubic-bezier(" + timing.ease.join(",") + ")";
  const active = new Map();
  // A gesture supersedes the last one. Never let a stale completion reset
  // another animation. Only the presentation layer is animated.
  function finish(node) {
    const pending = active.get(node);
    if (!pending) return;
    active.delete(node);
    pending.run.cancel();
    pending.clean?.();
  }
  function play(node, frames, duration, clean, easing = ease) {
    if (!node) { clean?.(); return; }
    finish(node);
    if (!allow.matches || document.hidden || !node.isConnected || !node.animate) { clean?.(); return; }
    const run = node.animate(frames, {duration, easing});
    active.set(node, {run,clean});
    const done = () => { if (active.get(node)?.run === run) finish(node); };
    run.finished.then(done, done);
  }
  function cancel() { for (const node of active.keys()) finish(node); }
  allow.addEventListener("change", cancel);
  addEventListener("pagehide", cancel);
  document.addEventListener("visibilitychange", () => { if (document.hidden) cancel(); });
  function slide(from, to) {
    if (!allow.matches || !from || !to || from === to || !to.animate || document.hidden) return;
    const holder = to.parentElement;
    const prior = holder.querySelector(".selection-glide");
    // Measure the running highlight itself if a second choice interrupts.
    const a = (prior || from).getBoundingClientRect();
    const b = to.getBoundingClientRect();
    if (prior) finish(prior);
    if (!a.width || !b.width || Math.abs(a.top - b.top) > b.height) return;
    const chip = document.createElement("i");
    chip.className = "selection-glide";
    chip.setAttribute("aria-hidden", "true");
    to.classList.add("gliding");
    to.append(chip);
    const x = (a.left + a.width/2) - (b.left + b.width/2);
    play(chip, [
      {transform:"translateX("+x+"px) scaleX("+ a.width/b.width +")"},
      {transform:"translateX(0) scaleX(1)"}
    ], timing.durations.settle, () => { chip.remove(); to.classList.remove("gliding"); });
  }
  // Present the new value immediately. Only the glyph moves, never count
  // through invented numerical values or duplicate text for screen readers.
  function roll(node, next, change, direct = false) {
    if (!node) return;
    finish(node);
    if (node.textContent === next) return;
    node.textContent = next;
    if (direct || !change || !allow.matches) return;
    const y = Math.sign(change) * timing.distance.countLift;
    play(node, [
      {opacity:.64,transform:"translateY("+y+"px)"},
      {opacity:1,transform:"translateY(0)"}
    ], timing.durations.count);
  }
  refresh();
  return {allow,reduce,timing,play,finish,slide,roll,ease};
})();
