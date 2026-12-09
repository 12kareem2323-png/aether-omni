const notebook = document.querySelector("#notebook");
const editor = notebook.querySelector("#demo-text");
const heading = notebook.querySelector("#notebook-title");
const accept = notebook.querySelector("#accept-hint");
const hint = notebook.querySelector("#demo-hint");
const reset = notebook.querySelector("#reset-page");

const pages = {
  lab: { title: heading.textContent, text: editor.defaultValue },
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

function currentSuggestion() {
  if (dismissed || editor.selectionStart !== editor.value.length || editor.selectionEnd !== editor.value.length) return null;
  return suggestion(editor.value);
}

function renderHint() {
  const next = currentSuggestion();
  const label = next ? "Suggestion: " + next.insert.trim() : "Try /today or 10 plus 5.";
  if (hint.textContent !== label) hint.textContent = label;
  accept.disabled = !next;
  reset.disabled = editor.value === pages[currentPage].text;
}

function insertSuggestion() {
  const next = currentSuggestion();
  if (!next) return;
  const end = editor.value.length;
  editor.setRangeText(next.insert, end - next.remove, end, "end");
  editor.focus({ preventScroll: true });
  renderHint();
}

function showPage(key) {
  currentPage = key;
  dismissed = false;
  heading.textContent = pages[key].title;
  editor.value = drafts.get(key) ?? pages[key].text;
  editor.setSelectionRange(editor.value.length, editor.value.length);
  for (const button of notebook.querySelectorAll("[data-page]")) {
    button.setAttribute("aria-pressed", String(button.dataset.page === key));
  }
  renderHint();
}

notebook.addEventListener("click", (event) => {
  const button = event.target.closest("button");
  if (!button) return;
  if (button.dataset.page && button.dataset.page !== currentPage) {
    drafts.set(currentPage, editor.value);
    showPage(button.dataset.page);
  }
  if (button.dataset.theme) {
    notebook.dataset.paper = button.dataset.theme;
    for (const option of notebook.querySelectorAll("[data-theme]")) {
      option.setAttribute("aria-pressed", String(option === button));
    }
  }
});

editor.addEventListener("input", () => { dismissed = false; renderHint(); });
editor.addEventListener("selectionchange", renderHint);
editor.addEventListener("select", renderHint);
editor.addEventListener("click", renderHint);
editor.addEventListener("keyup", renderHint);
editor.addEventListener("keydown", (event) => {
  if (event.isComposing || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (!currentSuggestion()) return;
  if (event.key === "Escape") {
    dismissed = true;
    renderHint();
  } else if (event.key === "Tab") {
    event.preventDefault();
    insertSuggestion();
  }
});
accept.addEventListener("click", insertSuggestion);
reset.addEventListener("click", () => {
  drafts.delete(currentPage);
  showPage(currentPage);
  editor.focus({ preventScroll: true });
});
notebook.querySelector("#export-page").addEventListener("click", () => {
  const title = pages[currentPage].title;
  const file = new Blob(["# " + title + "\n\n" + editor.value + "\n"], {type: "text/markdown;charset=utf-8"});
  const url = URL.createObjectURL(file);
  const link = document.createElement("a");
  link.href = url;
  link.download = title + ".md";
  notebook.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
});

editor.readOnly = false;
for (const control of notebook.querySelectorAll("[data-demo-control]")) control.hidden = false;
showPage(currentPage);
