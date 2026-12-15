// Artwork comes from the Mac app’s SwiftUI renderer. A saved note can
// only select a known name and can never supply an image URL.
(() => {
  "use strict";
  const styles = new Map([
    ["alpine", "First light"], ["ember", "Painted dunes"], ["fjord", "Northern sky"],
    ["sakura", "Spring tide"], ["orbit", "Orbit"], ["cyanotype", "Blueprint"],
    ["waves", "Open sea"], ["lavender", "Afterglow"],
  ]);
  const samples = {force:"cyanotype", journal:"alpine", study:"sakura", lecture:"orbit", pendulum:"waves"};
  const dialog = notebook.querySelector("#cover-picker");
  const launch = notebook.querySelector("#page-cover");
  const banner = notebook.querySelector("#cover-banner");
  const image = banner.querySelector("img");
  const more = notebook.querySelector("#style-cover");
  const grid = dialog.querySelector("#cover-options");
  const remove = dialog.querySelector("#cover-remove");
  let openedPage, returnTo;
  const url = id => "assets/covers/" + id + ".webp";

  function selected() {
    const page = pages[currentPage];
    const id = page.cover ?? (page.personal ? "" : samples[currentPage]);
    return styles.has(id) ? id : "";
  }
  function draw() {
    const id = selected();
    const label = id ? "Change cover" : "Add a cover";
    launch.hidden = more.hidden = false;
    launch.title = more.textContent = label;
    launch.setAttribute("aria-label", label);
    banner.hidden = !id;
    if (id) {
      image.src = url(id);
      banner.setAttribute("aria-label", "Change cover, " + styles.get(id));
    } else image.removeAttribute("src");
  }
  function choose(id) {
    if (openedPage === currentPage && (id === "" || styles.has(id))) {
      pages[currentPage].cover = id;
      draw();
      persistCurrentNote();
      if (id && !motionSetting.matches) banner.animate?.([
        {transform:"translateY(-6px) scale(.985)", opacity:.35}, {transform:"none", opacity:1}
      ], {duration:310, easing:"cubic-bezier(.2,.85,.26,1)"});
    }
    dialog.close();
  }
  function buildOptions() {
    if (grid.childElementCount) return;
    for (const [id, title] of styles) {
      const button = document.createElement("button");
      button.type = "button";
      button.dataset.art = id;
      const preview = new Image(1280, 292);
      preview.alt = "";
      preview.src = url(id);
      button.append(preview, document.createTextNode(title));
      button.addEventListener("click", () => choose(id));
      grid.append(button);
    }
  }
  notebook.querySelectorAll("[data-choose-cover]").forEach(button => {
    button.addEventListener("click", () => {
      const id = selected();
      returnTo = button;
      openedPage = currentPage;
      buildOptions();
      for (const option of grid.children) option.setAttribute("aria-pressed", String(id === option.dataset.art));
      dialog.querySelector("#cover-hint").textContent = pages[currentPage].personal ?
        "The cover stays in this browser. It won’t change the Markdown you download." :
        "This is an example. Create a note to keep your cover in this browser.";
      remove.disabled = !id;
      dialog.showModal();
      (grid.querySelector('[aria-pressed="true"]') || grid.firstElementChild).focus({preventScroll:true});
    });
  });
  remove.addEventListener("click", () => choose(""));
  dialog.addEventListener("close", () => (returnTo?.hidden ? launch : returnTo)?.focus({preventScroll:true}));
  notebook.addEventListener("pagechange", draw);
  draw();
})();
