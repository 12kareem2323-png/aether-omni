// One preference for the vista, reading transitions, pen and spring demos.
// The website can quiet motion, never override a system request to reduce it.
const deskMotion = (() => {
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
  refresh();
  return {allow,reduce};
})();
