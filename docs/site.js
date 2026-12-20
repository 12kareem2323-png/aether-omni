const tablist = document.querySelector(".tabs");
const tabs = [...tablist.querySelectorAll("[role=tab]")];
const panel = document.querySelector("#workspace-panel");
const fieldView = document.createElement("template");
fieldView.content.append(...Array.from(panel.children, (child) => child.cloneNode(true)));
const views = {
  import: document.querySelector("#view-import"),
  pendulum: fieldView,
  study: document.querySelector("#view-study"),
  board: document.querySelector("#view-board"),
};

function recordFieldReading(length, period) {
  appendNotebookEntry("pendulum", "String length: " + length + "\nPredicted period: " + period);
}

let leavePanel = mountFieldLab(panel, recordFieldReading);

function selectMode(current) {
  if (current.getAttribute("aria-selected") === "true") return;

  const prior = tabs.find(tab => tab.getAttribute("aria-selected") === "true");
  leavePanel?.();
  leavePanel = null;
  for (const tab of tabs) {
    const active = tab === current;
    tab.setAttribute("aria-selected", String(active));
    tab.tabIndex = active ? 0 : -1;
  }

  deskMotion.slide(prior, current);
  panel.setAttribute("aria-labelledby", current.id);
  panel.replaceChildren(views[current.dataset.mode].content.cloneNode(true));
  if (current.dataset.mode === "pendulum") leavePanel = mountFieldLab(panel, recordFieldReading);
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

  if (button.hasAttribute("data-keep-recap")) {
    const points = [...panel.querySelectorAll("#recap-result p")].map(line => "- " + line.textContent.trim());
    appendNotebookEntry("lecture", "## Last five minutes\n\n" + points.join("\n"));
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


// Use the same tab activation for links, direct visits and browser history.
function selectLinkedTab(hash) {
  const linked = tabs.find(tab => "#" + tab.id === hash);
  if (linked) selectMode(linked);
}
selectLinkedTab(location.hash);
document.addEventListener("click", event => {
  const link = event.target.closest('a[href^="#"]');
  if (link && !event.ctrlKey && !event.metaKey && !event.shiftKey && !event.altKey) selectLinkedTab(link.hash);
});
window.addEventListener("hashchange", () => selectLinkedTab(location.hash));
