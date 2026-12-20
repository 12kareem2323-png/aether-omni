import { animate } from "motion/mini";

// The DOM keeps its place and its focus, including the focused native field.
// Guard against older "finished" promises clearing a more recent interaction.
const active = new Map();
function cancel() {
  for (const control of active.values()) control.cancel();
  active.clear();
}
function reveal(nodes, distance = 8) {
  cancel();
  if (!deskMotion.allow.matches || document.hidden || !Element.prototype.animate) return;
  nodes.filter(node => node.getClientRects().length).forEach((node, i) => {
    const {durations,ease} = deskMotion.timing;
    // Click targets stay put, including during the initial reveal.
    const word = node.closest(".alpine-title");
    const frames = {opacity:[word ? .55 : .72,1]};
    if (word) frames.transform = ["translateY(" + distance + "px) rotate(.8deg)", "translateY(0px) rotate(0deg)"];
    else if (node.classList.contains("paper-title")) frames.transform = ["scale(.952)", "scale(1)"];
    else if (!node.classList.contains("actions")) frames.transform = ["translateY(" + distance/2 + "px)", "translateY(0px)"];
    const handle = animate(node, frames, {duration:durations.reveal/1000, delay:i*durations.stagger/1000, ease:[...ease]});
    active.set(node, handle);
    function restore() {
      if (active.get(node) !== handle) return;
      active.delete(node);
      handle.cancel();
    }
    handle.finished.then(restore, restore);
  });
}
deskMotion.allow.addEventListener("change", cancel);
document.addEventListener("visibilitychange", () => { if (document.hidden) cancel(); });
window.addEventListener("pagehide", cancel);
window.AetherMotion.surface = {reveal,cancel};
