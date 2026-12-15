// Interactive visitor notebook. This demo only looks through local browser
// pages. The desktop models and the student's Mac vault are never accessed.
(() => {
  "use strict";
  const nav = document.querySelector(".mast");
  const menu = nav.querySelector(".nav-menu");
  const closeMenu = () => {
    menu.setAttribute("aria-expanded", "false");
    nav.classList.remove("open");
  };
  menu.hidden = false;
  const firstLink = nav.querySelector("#nav-links a");
  menu.addEventListener("click", e => {
    const open = nav.classList.toggle("open");
    menu.setAttribute("aria-expanded", String(open));
    // The links precede the menu button in tab order. Keyboard users
    // should arrive on the first link without having to tab backwards.
    if (open && e.detail === 0) firstLink.focus({preventScroll: true});
  });
  document.addEventListener("click", e => {
    if (!menu.contains(e.target)) closeMenu();
  });
  // A WebKit pointer click can leave focus on the document body.
  document.addEventListener("keydown", e => {
    if (e.key === "Escape" && !e.isComposing && nav.classList.contains("open")) {
      e.preventDefault();
      closeMenu();
      menu.focus({preventScroll: true});
    }
  });
  document.addEventListener("focusin", event => {
    if (nav.classList.contains("open") && !nav.contains(event.target)) closeMenu();
  });
  matchMedia("(max-width: 940px)").addEventListener("change", closeMenu);

  const compact = matchMedia("(max-width: 900px)");
  const toggle = document.querySelector("#tools-toggle");
  const tools = document.querySelector("#tools-pane");
  const find = document.querySelector("#find-line");
  const list = document.querySelector("#found-passages");
  const info = document.querySelector("#result-hint");
  const online = document.querySelector("#search-online");
  const searchPanel = tools.querySelector('[data-tool-panel="find"]');
  let activeTool = "insert";
  toggle.hidden = false;

  function setPane(open) {
    tools.hidden = !open;
    toggle.setAttribute("aria-expanded", String(open));
  }
  function showTool(name, moveFocus) {
    const changed = name !== activeTool;
    activeTool = name;
    setPane(true);
    for (const button of tools.querySelectorAll("[data-tool]")) {
      button.setAttribute("aria-pressed", String(button.dataset.tool === name));
    }
    for (const panel of tools.querySelectorAll("[data-tool-panel]")) {
      panel.hidden = panel.dataset.toolPanel !== name;
      if (!panel.hidden && changed && !motionSetting.matches) {
        panel.animate?.([{opacity: .2, transform: "translateY(5px)"}, {opacity: 1, transform: "none"}],
          {duration: 175, easing: "cubic-bezier(.18,.76,.32,1)"});
      }
    }
    if (name === "find") {
      search();
      if (moveFocus) find.focus({preventScroll: true});
    } else if (moveFocus) {
      tools.querySelector('[data-tool="' + name + '"]').focus({preventScroll: true});
    }
    if (compact.matches && moveFocus) tools.scrollIntoView({block: "nearest"});
  }

  setPane(!compact.matches);
  compact.addEventListener("change", () => {
    if (!tools.contains(document.activeElement)) setPane(!compact.matches);
  });
  toggle.addEventListener("click", () => {
    if (tools.hidden) showTool(activeTool, true);
    else setPane(false);
  });
  tools.addEventListener("keydown", event => {
    if (event.key === "Escape" && !find.value) {
      event.preventDefault();
      setPane(false);
      toggle.focus();
    }
  });
  for (const button of tools.querySelectorAll("[data-tool]")) {
    button.addEventListener("click", () => showTool(button.dataset.tool, button.dataset.tool === "find"));
  }
  for (const button of notebook.querySelectorAll("[data-open-search]")) {
    button.addEventListener("click", () => showTool("find", true));
  }
  notebook.querySelector("[data-show-themes]").addEventListener("click", () => showTool("style", true));
  document.querySelector(".demo-launch").addEventListener("click", e => {
    if (e.metaKey || e.shiftKey || e.ctrlKey || e.altKey) return;
    editor.focus({preventScroll: true});
  });

  // Keep the selection in one block. Every command uses the existing input
  // and autosave path, including when the caret follows an inline drawing.
  function insert(kind) {
    if (compact.matches) setPane(false);
    if (kind === "whiteboard") { insertBoard(); return; }
    const range = [editor.selectionStart, editor.selectionEnd];
    const chosen = editor.value.slice(...range);
    const line = editor.value.slice(0, range[0]).split("\n").at(-1);
    const lead = line.trim() ? "\n" : "";
    const date = new Intl.DateTimeFormat(undefined, {dateStyle: "long"}).format(new Date());
    let before = "", after = "", fill = "";
    switch (kind) {
      case "calendar": before = line && !/\s$/.test(line) ? " " : ""; fill = date; break;
      case "clipboard": before = lead + "- [ ] "; fill = chosen; break;
      case "heading": before = lead + "## "; fill = chosen; break;
      case "bullet": before = lead + "- "; fill = chosen; break;
      case "formula": before = lead + "$$ "; after = " $$"; fill = chosen || "F = ma"; break;
      default: return;
    }
    // Adding today's date should not erase the current selection.
    if (kind === "calendar" && chosen) range[0] = range[1];
    editor.focus({preventScroll: true});
    editor.setRangeText(before + fill + after, range[0], range[1], "end");
    if (after) editor.setSelectionRange(range[0] + before.length, range[0] + before.length + fill.length);
    editor.dispatchEvent(new Event("input", {bubbles: true}));
    editor.scrollIntoView({block: "nearest"});
  }
  for (const button of tools.querySelectorAll("[data-insert]")) {
    button.addEventListener("click", () => insert(button.dataset.insert));
  }

  const words = text => text.toLowerCase().normalize("NFKD").replace(/\p{M}/gu, "").match(/[\p{L}\p{N}]+/gu) || [];
  const stop = new Set("how what did do of and me it is a are where when was which for the does were in from on my to".split(" "));
  function jump(match) {
    if (!pages[match.key]) return;
    switchPage(match.key);
    if (compact.matches) setPane(false);
    const field = blocks.children[match.index];
    if (!field?.matches("textarea")) return;
    field.focus({preventScroll: true});
    if (field.value.slice(match.start, match.end) === match.text) field.setSelectionRange(match.start, match.end);
    field.scrollIntoView({block: "nearest"});
  }
  let timer;
  function search() {
    clearTimeout(timer);
    if (searchPanel.hidden) return;
    list.replaceChildren();
    const term = find.value.trim();
    const unique = [...new Set(words(term))].slice(0, 16);
    const filtered = unique.filter(w => !stop.has(w));
    const needles = filtered.length ? filtered : unique;
    online.hidden = !term || /^(\/|~|[a-z]:\\|file:|data:|javascript:)/i.test(term);
    if (online.hidden) online.removeAttribute("href");
    else online.href = "https://www.google.com/search?" + new URLSearchParams({q: term});
    if (!needles.length) {
      info.textContent = "This demo matches words in your pages. The Mac app also understands related ideas.";
      return;
    }
    const results = [];
    for (const key of Object.keys(pages)) {
      if (pages[key].source && !drafts.has(key) && key !== currentPage) continue;
      let best;
      const title = displayTitle(pages[key]);
      const titleTerms = new Set(words(title));
      const titleScore = needles.filter(word => titleTerms.has(word)).length;
      notebookTextParts(key).forEach((part, index) => {
        for (const match of part.slice(0, 100000).matchAll(/[^\r\n]+/g)) {
          const line = match[0].trim();
          if (!line) continue;
          const tokens = new Set(words(line));
          const hits = needles.filter(word => tokens.has(word)).length;
          if (!hits && !titleScore) continue;
          const score = 3 * hits + titleScore + (line.toLowerCase().includes(term.toLowerCase()) ? 2 : 0);
          if (best && best.score >= score) continue;
          const start = match.index + match[0].indexOf(line);
          best = {key, index, title, start, end: start + line.length, text: line, score};
        }
      });
      if (!best && titleScore) best = {key, index: 0, title, start: 0, end: 0, text: "", score: titleScore};
      if (best) results.push(best);
    }
    results.sort((a, b) => b.score - a.score);
    info.textContent = results.length ? "Matching passages · select to open" : "No matching words. Try a shorter question.";
    for (const result of results.slice(0, 5)) {
      const button = document.createElement("button");
      button.type = "button";
      const label = document.createElement("strong");
      label.textContent = result.title;
      const excerpt = document.createElement("span");
      excerpt.textContent = result.text.slice(0, 150) || "Open note";
      button.append(label, excerpt);
      button.addEventListener("click", () => jump(result));
      list.append(button);
    }
  }
  find.addEventListener("input", () => {
    online.hidden = true;
    list.replaceChildren();
    clearTimeout(timer);
    timer = setTimeout(search, 100);
  });
  find.addEventListener("keydown", e => {
    if (e.key === "Enter" && !e.isComposing) {
      e.preventDefault();
      search();
      list.firstElementChild?.focus();
    }
  });
  for (const button of tools.querySelectorAll("[data-example-query]")) {
    button.addEventListener("click", () => {
      find.value = button.dataset.exampleQuery;
      search();
    });
  }
  function refreshResults() {
    if (!tools.hidden && activeTool === "find") {
      clearTimeout(timer);
      timer = setTimeout(search, 130);
    }
  }
  for (const event of ["input", "pagechange", "librarychange"]) notebook.addEventListener(event, e => {
    if (e.target !== find) refreshResults();
  });
})();
