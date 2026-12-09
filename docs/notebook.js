const notebook = document.querySelector("#notebook");
const blocks = notebook.querySelector("#note-blocks");
let editor = blocks.querySelector("textarea");
const textTemplate = editor.cloneNode(false);
const save = notebook.querySelector("#export-page");
const heading = notebook.querySelector("#notebook-title");
const accept = notebook.querySelector("#accept-hint");
const hint = notebook.querySelector("#demo-hint");
const reset = notebook.querySelector("#reset-page");

const pages = {
  lab: { title: heading.textContent, text: editor.defaultValue },
  pendulum: { title: "Pendulum field notes", text: "Small-angle model · g = 9.81 m/s²", source: "#field-lab", back: "Back to field lab ↗" },
  lecture: { title: "Mechanics class brief", text: "Sample lecture · Rotational motion", source: "#tab-study", back: "Back to Study Studio ↗" },
  journal: { title: "Field journal", text: "A clear morning at the field station.\n\nObservation date: /today" },
  study: { title: "Colour theory", text: "Mixing paint · revision card\n\nThe three primary colours are red, yellow and " },
};
const drafts = new Map();
let currentPage = "lab";
let dismissed = false;

function suggestion(text) {
  // Only the current line participates. The browser demonstrates a small set
  // of examples; free-form model inference belongs to the native app.
  const line = text.slice(text.lastIndexOf("\n") + 1);
  const date = line.match(/(?:^|\s)(\/today|\/date|\/)$/i);
  if (date && (date[1] !== "/" || line.trim() !== "/")) {
    return { remove: date[1].length, insert: new Intl.DateTimeFormat(undefined, {dateStyle: "long"}).format(new Date()) };
  }

  // A complete pair of whole numbers, optionally following a field label.
  const expression = line.slice(line.lastIndexOf(":") + 1).trim();
  const math = expression.match(/^(-?\d{1,6})\s*(plus|minus|times|divided by|[+−×÷*/-])\s*(-?\d{1,6})$/i);
  if (math) {
    const a = Number(math[1]);
    const b = Number(math[3]);
    let value;
    switch (math[2].toLowerCase()) {
      case "+": case "plus": value = a + b; break;
      case "-": case "−": case "minus": value = a - b; break;
      case "*": case "×": case "times": value = a * b; break;
      default: if (b === 0) return null; value = a / b;
    }
    const rounded = Number(value.toFixed(6));
    const separator = rounded === value ? "= " : "≈ ";
    return { remove: 0, insert: (/\s$/.test(line) ? "" : " ") + separator + rounded };
  }
  if (line.trimEnd().toLowerCase() === "the three primary colours are red, yellow and") {
    return { remove: 0, insert: (/\s$/.test(line) ? "" : " ") + "blue." };
  }
  return null;
}

function boardCommand() {
  const at = editor.selectionStart;
  if (at !== editor.selectionEnd || dismissed) return false;
  const before = editor.value.slice(0, at);
  return /(?:^|\s)\/whiteboard$/i.test(before) && (at === editor.value.length || /\s/.test(editor.value[at]));
}

function currentSuggestion() {
  if (dismissed || editor.selectionStart !== editor.value.length || editor.selectionEnd !== editor.value.length) return null;
  return suggestion(editor.value);
}

function renderHint() {
  const board = boardCommand();
  const next = currentSuggestion();
  const label = board ? "Insert an inline whiteboard" : next ? "Suggestion: " + next.insert.trim() : "Try /whiteboard, /today or 10 plus 5.";
  if (hint.textContent !== label) hint.textContent = label;
  accept.querySelector("kbd").textContent = board ? "Enter" : "Tab";
  accept.disabled = !board && !next;
  reset.disabled = blocks.childElementCount === 1 && editor.value === pages[currentPage].text;
}

function makeEditor(text, first = false) {
  const field = textTemplate.cloneNode(false);
  field.readOnly = false;
  field.value = text;
  if (!first) {
    field.removeAttribute("id");
    field.setAttribute("aria-label", "Continue writing below the whiteboard");
    field.placeholder = "Continue writing…";
  }
  // Older WebKit versions only dispatch selectionchange on the document.
  field.addEventListener("select", () => { if (field === editor) renderHint(); });
  return field;
}

function fitEditor(field) {
  if (!blocks.classList.contains("with-boards")) return;
  field.style.height = "0px";
  field.style.height = field.scrollHeight + "px";
}

function updateLayout() {
  const hasBoard = blocks.childElementCount > 1;
  blocks.classList.toggle("with-boards", hasBoard);
  save.firstChild.textContent = hasBoard ? "Save note + drawings " : "Save .md ";
  save.title = hasBoard ? "Download Markdown and SVG drawings together as a ZIP" : "Download Markdown";
  if (hasBoard) {
    for (const field of blocks.querySelectorAll("textarea")) fitEditor(field);
  } else {
    blocks.firstElementChild.style.removeProperty("height");
  }
}

function insertBoard() {
  const text = editor.value;
  const at = editor.selectionEnd;
  const start = boardCommand() ? at - "/whiteboard".length : at;
  let before = text.slice(0, start);
  let after = text.slice(at);
  // The block itself provides the line break on either side.
  if (before.endsWith("\n")) before = before.slice(0, -1);
  if (after.startsWith("\n")) after = after.slice(1);

  editor.value = before;
  const board = createInlineBoard();
  board.classList.add("appearing");
  board.addEventListener("animationend", () => board.classList.remove("appearing"), {once: true});
  const below = makeEditor(after);
  editor.after(board, below);
  below.setSelectionRange(0, 0);
  editor = below;
  dismissed = false;
  updateLayout();
  renderHint();
  const surface = board.querySelector(".board-surface");
  surface.focus({preventScroll: true});
  board.scrollIntoView({block: "nearest", behavior: "instant"});
}

function insertSuggestion() {
  if (boardCommand()) { insertBoard(); return; }
  const next = currentSuggestion();
  if (!next) return;
  const end = editor.value.length;
  editor.setRangeText(next.insert, end - next.remove, end, "end");
  editor.focus({preventScroll: true});
  fitEditor(editor);
  renderHint();
}

function showPage(key) {
  currentPage = key;
  dismissed = false;
  heading.textContent = pages[key].title;
  const back = notebook.querySelector("#return-to-workspace");
  back.hidden = !pages[key].source;
  if (!back.hidden) {
    back.href = pages[key].source;
    back.textContent = pages[key].back;
  }
  const draft = drafts.get(key);
  drafts.delete(key);
  blocks.replaceChildren(...(draft ?? [makeEditor(pages[key].text, true)]));
  editor = blocks.firstElementChild;
  editor.setSelectionRange(editor.value.length, editor.value.length);
  for (const button of notebook.querySelectorAll("[data-page]")) {
    button.setAttribute("aria-pressed", String(button.dataset.page === key));
  }
  updateLayout();
  renderHint();
}

function switchPage(key) {
  if (currentPage === key) return;
  drafts.set(currentPage, [...blocks.children]);
  showPage(key);
}

function appendNotebookEntry(key, entry) {
  notebook.querySelector('[data-page="' + key + '"]').hidden = false;
  switchPage(key);
  // Append after the last drawing or paragraph, preserving the visitor's work.
  editor = blocks.lastElementChild;
  const prefix = editor.value ? "\n\n" : "";
  editor.setRangeText(prefix + entry + "\n", editor.value.length, editor.value.length, "end");
  dismissed = false;
  fitEditor(editor);
  renderHint();
  if (location.hash !== "#notebook") history.pushState(null, "", "#notebook");
  editor.focus({preventScroll: true});
  editor.scrollTop = editor.scrollHeight;
  editor.scrollIntoView({block: "center", behavior: "instant"});
}

notebook.addEventListener("click", event => {
  const button = event.target.closest("button");
  if (!button) return;
  if (button.hasAttribute("data-remove-board")) {
    const board = button.closest(".inline-board");
    const before = board.previousElementSibling;
    const after = board.nextElementSibling;
    const join = before.value && after.value ? "\n" : "";
    const caret = before.value.length + join.length;
    before.value += join + after.value;
    board.remove();
    after.remove();
    editor = before;
    editor.setSelectionRange(caret, caret);
    dismissed = false;
    updateLayout();
    editor.focus({preventScroll: true});
    renderHint();
  }
  if (button.dataset.page && button.dataset.page !== currentPage) {
    switchPage(button.dataset.page);
    if (matchMedia("(prefers-reduced-motion: no-preference)").matches) {
      heading.animate?.([{opacity: .55, transform: "translateY(3px)"}, {opacity: 1, transform: "none"}],
        {duration: 160, easing: "ease-out"});
    }
  }
  if (button.dataset.theme) {
    notebook.dataset.paper = button.dataset.theme;
    for (const option of notebook.querySelectorAll("[data-theme]")) {
      option.setAttribute("aria-pressed", String(option === button));
    }
  }
});

blocks.addEventListener("focusin", event => {
  if (!event.target.matches("textarea")) return;
  if (editor !== event.target) dismissed = false;
  editor = event.target;
  renderHint();
});
blocks.addEventListener("input", event => {
  if (!event.target.matches("textarea")) return;
  editor = event.target;
  dismissed = false;
  fitEditor(editor);
  renderHint();
});
document.addEventListener("selectionchange", () => {
  if (document.activeElement === editor) renderHint();
});
for (const type of ["click", "keyup", "selectionchange"]) {
  blocks.addEventListener(type, event => { if (event.target === editor) renderHint(); });
}
blocks.addEventListener("keydown", event => {
  if (event.target !== editor || event.isComposing || event.keyCode === 229 || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  const board = boardCommand();
  if (!board && !currentSuggestion()) return;
  if (event.key === "Escape") {
    dismissed = true;
    renderHint();
  } else if (event.key === "Tab" || (board && event.key === "Enter")) {
    event.preventDefault();
    insertSuggestion();
  }
});
// Software keyboards can request a line break without a hardware key event.
blocks.addEventListener("beforeinput", event => {
  if (event.target === editor && event.cancelable && !event.isComposing &&
      ["insertLineBreak", "insertParagraph"].includes(event.inputType) && boardCommand()) {
    event.preventDefault();
    insertBoard();
  }
});
let measuredWidth = 0;
if (window.ResizeObserver) {
  new ResizeObserver(([entry]) => {
    if (measuredWidth === entry.contentRect.width) return;
    measuredWidth = entry.contentRect.width;
    for (const field of blocks.querySelectorAll("textarea")) fitEditor(field);
  }).observe(blocks);
}
accept.addEventListener("click", insertSuggestion);
notebook.querySelector("#add-board").addEventListener("click", insertBoard);
reset.addEventListener("click", () => {
  drafts.delete(currentPage);
  showPage(currentPage);
  editor.focus({preventScroll: true});
});

save.addEventListener("click", async () => {
  const title = pages[currentPage].title;
  const files = [];
  const parts = [...blocks.children].map(block => {
    if (block.matches("textarea")) return block.value;
    const number = files.length + 1;
    const name = "drawings/whiteboard-" + number + ".svg";
    files.push({name, input: exportInlineBoard(block)});
    return "![Whiteboard " + number + "](" + name + ")";
  });
  const markdown = "# " + title + "\n\n" + parts.join("\n\n") + "\n";
  let file = new Blob([markdown], {type: "text/markdown;charset=utf-8"});
  let filename = title + ".md";
  if (files.length) {
    save.disabled = true;
    try {
      const {downloadZip} = await import("./assets/client-zip-2.5.0/index.js");
      file = await downloadZip([{name: filename, input: markdown}, ...files]).blob();
      filename = title + ".zip";
    } catch {
      hint.textContent = "The drawings could not be packaged. Your page is still here. Try saving again.";
      return;
    } finally {
      save.disabled = false;
    }
  }
  const url = URL.createObjectURL(file);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  notebook.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
});

for (const control of notebook.querySelectorAll("[data-demo-control]")) control.hidden = false;
showPage(currentPage);
