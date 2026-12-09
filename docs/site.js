const tablist = document.querySelector(".tabs");
const tabs = [...tablist.querySelectorAll("[role=tab]")];
const panel = document.querySelector("#workspace-panel");
const importView = document.createElement("template");
importView.content.append(...Array.from(panel.children, (child) => child.cloneNode(true)));
const views = {
  import: importView,
  study: document.querySelector("#view-study"),
  board: document.querySelector("#view-board"),
};

function selectMode(current) {
  if (current.getAttribute("aria-selected") === "true") return;

  for (const tab of tabs) {
    const active = tab === current;
    tab.setAttribute("aria-selected", String(active));
    tab.tabIndex = active ? 0 : -1;
  }

  panel.setAttribute("aria-labelledby", current.id);
  panel.replaceChildren(views[current.dataset.mode].content.cloneNode(true));
}

tablist.addEventListener("click", (event) => {
  const tab = event.target.closest("[role=tab]");
  if (tab) selectMode(tab);
});

tablist.addEventListener("keydown", (event) => {
  const index = tabs.indexOf(event.target);
  if (index === -1) return;

  const destinations = {
    ArrowLeft: (index + tabs.length - 1) % tabs.length,
    ArrowRight: (index + 1) % tabs.length,
    Home: 0,
    End: tabs.length - 1,
  };
  const next = destinations[event.key];
  if (!Number.isInteger(next)) return;

  event.preventDefault();
  selectMode(tabs[next]);
  tabs[next].focus();
});

panel.addEventListener("click", (event) => {
  const button = event.target.closest("button");
  if (!button) return;

  if (button.hasAttribute("data-convert")) {
    const result = panel.querySelector("#conversion-result");
    const show = result.hidden;
    result.hidden = !show;
    panel.querySelector("[data-search-example]").hidden = !show;
    button.setAttribute("aria-expanded", String(show));
    button.textContent = show ? "Reset example" : "Run the example →";
  }

  if (button.hasAttribute("data-recap")) {
    const result = panel.querySelector("#recap-result");
    const show = result.hidden;
    result.hidden = !show;
    panel.querySelector("[data-recap-placeholder]").hidden = show;
    button.setAttribute("aria-expanded", String(show));
    button.textContent = show ? "Hide the example recap" : "Show the example recap →";
  }
});

panel.addEventListener("input", (event) => {
  if (event.target.id !== "arm-length") return;
  const slider = event.target;
  const length = slider.valueAsNumber;
  const lever = panel.querySelector("[data-lever]");
  slider.setAttribute("aria-valuetext", length + " metres");
  lever.style.setProperty("--arm", (length / 3 * 70) + "%");
  lever.setAttribute("aria-label", "10 newtons acting " + length + " metres from the pivot");
  lever.querySelector(".lever-distance").textContent = length + " m";
  panel.querySelector("[data-length]").textContent = length + " m";
  panel.querySelector("[data-torque]").textContent = "10 N × " + length + " m = " + 10 * length + " N·m";
});
