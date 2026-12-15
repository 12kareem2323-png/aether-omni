// One preference for the vista, reading transitions, pen and spring demos.
// The website can quiet motion, never override a system request to reduce it.
const deskMotion = (() => {
  const system = matchMedia("(prefers-reduced-motion: reduce)");
  const screen = matchMedia("screen");
  const toggle = document.querySelector(".quiet-toggle");
  const storageKey = "aether-motion";
  let quiet = false;
  try { quiet = localStorage.getItem(storageKey) === "quiet"; } catch { /* Tab only. */ }
  class Setting extends EventTarget {
    constructor(reduced) { super(); this.reduced = reduced; }
    get matches() { return this.reduced === (system.matches || quiet || !screen.matches); }
  }
  const allow = new Setting(false), reduce = new Setting(true);
  function refresh() {
    document.documentElement.toggleAttribute("data-quiet", reduce.matches);
    toggle.hidden = system.matches;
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
  system.addEventListener("change", refresh);
  screen.addEventListener("change", refresh);
  refresh();
  return {allow,reduce};
})();
