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

  if (button.hasAttribute("data-annotation")) {
    const active = panel.querySelector("[data-lever]").classList.toggle("focus-distance");
    button.setAttribute("aria-pressed", String(active));
    panel.querySelector("[data-board-key]").textContent = active
      ? "Lever arm highlighted. It measures 2 m from the pivot."
      : "Force shown at the end of the beam.";
  }
});
