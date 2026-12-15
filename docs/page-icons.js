// Emoji stay in the browser's notebook record, separate from the Markdown.
(() => {
  "use strict";
  const icons = [
    ["📚","Books"], ["🧠","Brain"], ["🚀","Rocket"], ["⚙️","Mechanics"], ["⚡","Electricity"], ["🔬","Microscope"],
    ["📐","Geometry"], ["🧪","Chemistry"], ["🪐","Planet"], ["🧮","Maths"], ["🧬","Biology"], ["🌱","Seedling"],
    ["💡","Idea"], ["✏️","Pencil"], ["🧲","Magnet"], ["🌊","Wave"], ["🍊","Orange"], ["🌙","Moon"],
    ["🧭","Compass"], ["📌","Pin"], ["🎧","Headphones"], ["🎨","Art"], ["🎹","Piano"], ["🎬","Film"],
    ["📷","Camera"], ["🪴","Plant"], ["✨","Stars"], ["💜","Heart"], ["🎯","Target"], ["✅","Done"],
  ];
  const launch = document.querySelector("#page-icon");
  const picker = document.querySelector("#icon-picker");
  const find = picker.querySelector("input");
  const grid = picker.querySelector("#emoji-set");
  const original = launch.firstElementChild;
  const byTag = new Map(icons);
  function draw() {
    const value = pages[currentPage]?.emoji;
    const chosen = byTag.get(value);
    launch.replaceChildren(chosen ? value : original);
    launch.title = chosen ? "Change icon · " + chosen : "Change note icon";
    const row = rail.querySelector('[data-page="' + currentPage + '"]');
    if (row) {
      if (chosen) row.dataset.emoji = value;
      else delete row.dataset.emoji;
    }
  }
  function change(value) {
    pages[currentPage].emoji = value;
    draw();
    persistCurrentNote();
    notebook.dispatchEvent(new Event("librarychange"));
    picker.close();
    if (!motionSetting.matches) launch.animate?.([
      {transform: "scale(.73) rotate(-9deg)"}, {transform: "scale(1.15) rotate(4deg)"}, {transform: "none"}
    ], {duration: 340, easing: "cubic-bezier(.18,.8,.24,1)"});
  }
  for (const [value, name] of icons) {
    const control = document.createElement("button");
    control.type = "button";
    control.textContent = value;
    control.title = name;
    control.setAttribute("aria-label", name);
    control.addEventListener("click", () => change(value));
    grid.append(control);
  }
  function filter() {
    const term = find.value.trim().toLowerCase();
    for (const button of grid.children) {
      button.hidden = !button.title.toLowerCase().includes(term) && !button.textContent.includes(term);
      button.setAttribute("aria-pressed", String(button.textContent === pages[currentPage]?.emoji));
    }
    grid.classList.toggle("no-match", !grid.querySelector("button:not([hidden])"));
  }
  launch.hidden = false;
  launch.addEventListener("click", () => {
    find.value = "";
    filter();
    picker.showModal();
    find.focus({preventScroll: true});
  });
  find.addEventListener("input", filter);
  find.addEventListener("keydown", event => {
    if (event.key === "Enter" && !event.isComposing) grid.querySelector("button:not([hidden])")?.click();
  });
  picker.querySelector("#default-icon").addEventListener("click", () => change(""));
  notebook.addEventListener("pagechange", draw);
  draw();
})();
