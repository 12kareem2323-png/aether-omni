// One short-lived iframe per comparison. Never read the actual notebook.
import {mount} from "preview-engine";

const root = document.querySelector("#stage");
const slider = document.querySelector("input");
const detail = document.querySelector("output");
const warning = document.querySelector("#warning");
const reduced = matchMedia("(prefers-reduced-motion: reduce)");
let active, closed = false;
function seek(n, direct = false) {
  if (closed) return;
  const step = Math.min(18, Math.max(2, Math.round(n)));
  slider.value = step;
  const m = (step / 10).toFixed(1);
  // Only the secondary cue can trail. Readout and control always agree.
  detail.value = m + " m · left " + (120 - step * 6) + " N · right " + step * 6 + " N";
  slider.setAttribute("aria-valuetext", detail.value);
  active?.draw(step, direct || reduced.matches || document.hidden);
}
function immediate() { seek(+slider.value, true); }
function release() {
  if (closed) return;
  closed = true;
  active?.dispose();
  reduced.removeEventListener("change", immediate);
  document.removeEventListener("visibilitychange", immediate);
  root.replaceChildren();
}
try {
  active = mount(root, step => seek(step, true));
  slider.addEventListener("input", () => seek(+slider.value));
  reduced.addEventListener("change", immediate);
  document.addEventListener("visibilitychange", immediate);
  addEventListener("pagehide", release, {once:true});
  immediate();
  document.body.dataset.ready = "yes";
} catch (error) {
  root.replaceChildren();
  root.hidden = true;
  warning.hidden = false;
  document.body.dataset.ready = "fallback";
  immediate();
  slider.addEventListener("input", immediate);
  console.warn(error.message);
}
// A focused control in a sandboxed frame does not bubble Escape to its dialog.
addEventListener("keydown", event => {
  if (event.key === "Escape") {
    event.preventDefault();
    parent.postMessage("aether-preview-close","*");
  }
});
