const views = {
  import: ["Import", "Available in the preview"],
  study: ["Study Studio", "Planned · interactive concept"],
  board: ["Whiteboard", "Planned · interactive concept"],
};

const modes = [...document.querySelectorAll("[data-mode]")];
const content = document.querySelector("#mode-content");
const windowTitle = document.querySelector("#window-title");
const windowLabel = document.querySelector("#window-label");

for (const button of modes) {
  button.addEventListener("click", () => {
    const mode = button.dataset.mode;
    const [title, label] = views[mode];
    for (const tab of modes) {
      tab.setAttribute("aria-pressed", String(tab === button));
    }
    windowTitle.textContent = title;
    windowLabel.textContent = label;
    content.replaceChildren(document.querySelector("#view-" + mode).content.cloneNode(true));
  });
}

content.addEventListener("click", (event) => {
  const button = event.target.closest("[data-import]");
  if (!button) return;
  const result = content.querySelector("[data-result]");
  result.hidden = false;
  button.textContent = "Run the sample again";
});
