// A common secondary cue for the three numeric interpolation experiments.
export function cue(root) {
  root.className = "track";
  const dot = document.createElement("span");
  root.append(dot);
  return n => {
    dot.style.transform = "translateX(" + (13 * n) + "px)";
    dot.dataset.position = n.toFixed(3);
  };
}
