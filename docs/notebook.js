const notebook = document.querySelector("#notebook");
const blocks = notebook.querySelector("#note-blocks");
let editor = blocks.querySelector("textarea");
const textTemplate = editor.cloneNode(false);
const save = notebook.querySelector("#export-page");
const saveMac = notebook.querySelector("#save-for-mac");
const transfer = notebook.querySelector(".mac-transfer");
const macResult = notebook.querySelector("#mac-result");
const transferActions = transfer.querySelector(".transfer-actions");
const shareZIP = transfer.querySelector("#share-mac-zip");
const shareStatus = transfer.querySelector("#share-mac-status");
let activeExport = null;
const heading = notebook.querySelector("#notebook-title");
const accept = notebook.querySelector("#accept-hint");
const hint = notebook.querySelector("#demo-hint");
const reset = notebook.querySelector("#reset-page");
const newNote = notebook.querySelector("#new-note");
const practiceNote = document.querySelector("#practice-note");
const practiceCheck = notebook.querySelector("#practice-check");
let practiceKey = "";
const titleInput = notebook.querySelector("#personal-title");
const deleteNote = notebook.querySelector("#delete-note");
const notebookWindow = notebook.querySelector("#notebook-window");
const expandButton = notebook.querySelector("#expand-notebook");
const paperStack = notebook.querySelector(".paper-stack");
const rail = notebook.querySelector(".library-rail");
const savedInk = new WeakMap();
const personalList = notebook.querySelector("#personal-list");
const localStatus = notebook.querySelector("#local-save-state");
const motionSetting = deskMotion.reduce;
let library;
const pageHeading = notebook.querySelector(".note-meta");
let saveSettle;
let saveKey;
let previousSave = "";
function stopArrival() { deskMotion.finish(pageHeading); }
for (const event of ["pointerdown","beforeinput","compositionstart"]) {
  notebook.addEventListener(event, stopArrival, {capture:true,passive:true});
}
let navigationCount = 0;

const pages = {
  lab: { title: heading.textContent, text: editor.defaultValue, topic: "Physics lab" },
  force: { title: "Force and motion", topic: "Mechanics",
    text: "A resultant force causes acceleration.\n\nWith a fixed mass, twice the force gives twice the acceleration.\n\nForce (N): 4 times 3" },
  pendulum: { title: "Pendulum field notes", text: "Small-angle model · g = 9.81 m/s²", source: "#field-lab", back: "Back to field lab ↗" },
  lecture: { title: "Mechanics class brief", text: "Sample lecture · Rotational motion", source: "#tab-study", back: "Back to Study Studio ↗" },
  journal: { title: "Field journal", text: "A clear morning at the field station.\n\nObservation date: /today" },
  study: { title: "Colour theory", text: "Mixing paint · revision card\n\nThe three primary colours are red, yellow and " },
};
const drafts = new Map();
let currentPage = "lab";
let dismissed = false;

function displayTitle(page) {
  return page.title.trim() || "Untitled note";
}

function notebookTextParts(key) {
  const draft = key === currentPage ? [...blocks.children] : drafts.get(key);
  if (draft) return draft.map(node => node.matches("textarea") ? node.value : "");
  const page = pages[key];
  return page.personal ? page.parts.map(part => typeof part === "string" ? part : "") : [page.text];
}
// The map has a few linked sample pages, shown in the rail on first open.
function ensureExampleRow(key) {
  const page = pages[key];
  if (!page || page.personal) return;
  const examples = rail.querySelector('[aria-label="Example notes"]');
  let row = examples.querySelector('[data-page="' + key + '"]');
  if (!row) {
    row = examples.querySelector('[data-page="lecture"]').cloneNode(true);
    row.dataset.page = key;
    row.lastChild.textContent = displayTitle(page);
    row.setAttribute("aria-pressed", "false");
    examples.append(row);
  }
  row.hidden = false;
}

function snapshotBlocks() {
  return [...blocks.children].map(block => {
    if (block.matches("textarea")) return block.value;
    if (!savedInk.has(block) || block.classList.contains("inking")) {
      savedInk.set(block, snapshotBoard(block));
    }
    return savedInk.get(block);
  });
}

function updateLibraryRow(key) {
  const page = pages[key];
  let button = personalList.querySelector('[data-page="' + key + '"]');
  if (!button) {
    button = document.createElement("button");
    button.type = "button";
    button.dataset.page = key;
    // Keep the name stable while typing. The excerpt distinguishes duplicate
    // titles as a description, without becoming part of the voice command.
    const excerpt = document.createElement("small");
    excerpt.id = "note-preview-" + key;
    excerpt.setAttribute("aria-hidden", "true");
    button.setAttribute("aria-describedby", excerpt.id);
    button.append(document.createElement("span"), excerpt);
    personalList.prepend(button);
  }
  const title = displayTitle(page);
  const preview = page.parts.find(part => typeof part === "string" && part.trim());
  button.setAttribute("aria-pressed", String(currentPage === key));
  button.title = title;
  button.firstElementChild.textContent = title;
  if (page.emoji) button.dataset.emoji = page.emoji;
  else delete button.dataset.emoji;
  button.lastElementChild.textContent = preview?.trim().split("\n", 1)[0].slice(0, 100)
    || (page.parts.length > 1 ? "Whiteboard" : "Empty note");
  notebook.querySelector("#personal-section").hidden = false;
}

function installRecord(record) {
  if (!/^note-[a-f0-9-]+$/i.test(record.id) || typeof record.title !== "string" ||
      !Array.isArray(record.parts) || record.parts.length % 2 !== 1 ||
      !record.parts.every((part, i) => i % 2 === 0 ? typeof part === "string" :
        isSavedBoard(part))) return;
  const emoji = typeof record.emoji === "string" && record.emoji.length <= 16 && /\p{Extended_Pictographic}/u.test(record.emoji) ? record.emoji : "";
  pages[record.id] = {...record, emoji, personal: true, status: "Saved in this browser"};
  if (record.practice === true && !practiceKey) {
    practiceKey = record.id;
    if (!newNote.disabled) refreshPractice();
  }
  updateLibraryRow(record.id);
  notebook.dispatchEvent(new Event('librarychange'));
}

function showSaveState() {
  const page = pages[currentPage];
  localStatus.hidden = !page.personal;
  const message = page.personal ? page.status : "";
  if (message === previousSave && currentPage === saveKey) return;
  const completed = saveKey === currentPage && previousSave === "Saving…" && message === "Saved in this browser";
  saveKey = currentPage;
  previousSave = message;
  clearTimeout(saveSettle);
  // Update the real state without delay. Only the decorative confirmation
  // waits for the end of a typing burst.
  const settledKey = currentPage;
  if (localStatus.textContent !== message) localStatus.textContent = message;
  localStatus.dataset.phase = message === "Saved in this browser" ? "saved" :
    message === "Saving…" ? "pending" : "offline";
  const stamp = notebook.querySelector(".save-stamp");
  deskMotion.finish(stamp);
  stamp.toggleAttribute("hidden", !page.personal);
  if (!completed || !deskMotion.allow.matches) return;
  saveSettle = setTimeout(() => {
    if (settledKey !== currentPage || page.status !== message || !deskMotion.allow.matches) return;
    deskMotion.play(stamp, [
      {transform:"scale(.88)",opacity:.65},
      {transform:"scale(1.08)",opacity:1,offset:.47},
      {transform:"scale(1)",opacity:1}
    ],deskMotion.timing.durations.confirm);
  }, deskMotion.timing.durations.settle + deskMotion.timing.durations.count);
}

function persistCurrentNote() {
  if (activeExport) clearMacExport();
  const key = currentPage, page = pages[key];
  if (!page.personal) return;
  page.parts = snapshotBlocks();
  if (page.practice) refreshPrediction(page.parts);
  updateLibraryRow(key);
  if (!library) {
    page.status = "Tab only · Download a copy to keep this note";
    showSaveState();
    return;
  }
  const previous = page.revision;
  const revision = crypto.randomUUID();
  page.revision = revision;
  page.status = "Saving…";
  showSaveState();
  const record = {id: key, title: page.title, emoji: page.emoji, cover: page.cover,
    created: page.created, revision, practice: page.practice === true, parts: page.parts};
  writePersonalNote(library, record, previous).then(preserved => {
    if (preserved) installRecord(preserved);
    if (page.revision === revision) page.status = "Saved in this browser";
  }).catch(() => {
    if (page.revision === revision) page.status = "Couldn’t save here · Download a copy";
  }).finally(() => { if (key === currentPage) showSaveState(); });
}

function rememberOpenNote(key) {
  try {
    if (pages[key].personal) sessionStorage.setItem("aether-omni.open-note", key);
    else sessionStorage.removeItem("aether-omni.open-note");
  } catch { /* Downloads and in-tab navigation still work. */ }
}

async function loadLibrary() {
  try {
    library = await openNoteLibrary();
    const records = await readPersonalNotes(library);
    records.sort((a, b) => a.created - b.created).forEach(installRecord);
    const last = sessionStorage.getItem("aether-omni.open-note");
    if (!navigationCount && !notebook.matches(":focus-within") && pages[last]?.personal) switchPage(last);
  } catch { /* When browser storage is unavailable, new notes can still be exported. */ }
  newNote.disabled = false;
  document.querySelector("#keep-beam").disabled = false;
  refreshPractice();
  practiceNote.closest(".film-practice").hidden = false;
}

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
  hint.parentElement.hidden = !!pages[currentPage].personal && !board && !next;
  const label = board ? "Insert an inline whiteboard" : next ? "Suggestion: " + next.insert.trim() : "Try /whiteboard, /today or 10 plus 5.";
  if (hint.textContent !== label) hint.textContent = label;
  accept.querySelector("kbd").textContent = board ? "Enter" : "Tab";
  accept.disabled = !board && !next;
  reset.disabled = pages[currentPage].personal || blocks.childElementCount === 1 && editor.value === pages[currentPage].text;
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

// When several inline sketches are present, measure all gaps in a single
// layout pass. A ResizeObserver must not synchronously resize its own target.
function fitVisibleEditors() {
  if (!blocks.classList.contains("with-boards")) return;
  const fields = [...blocks.querySelectorAll("textarea")];
  for (const field of fields) field.style.height = "0px";
  const heights = fields.map(field => field.scrollHeight);
  fields.forEach((field, i) => { field.style.height = heights[i] + "px"; });
}

function updateLayout() {
  const hasBoard = blocks.childElementCount > 1;
  blocks.classList.toggle("with-boards", hasBoard);
  save.firstChild.textContent = hasBoard ? "Save note + drawings " : "Save .md ";
  save.title = hasBoard ? "Download Markdown and SVG drawings together as a ZIP" : "Download Markdown";
  if (hasBoard) {
    fitVisibleEditors();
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
  // Never clip or scale a tablet target, even for a single frame.
  const below = makeEditor(after);
  editor.after(board, below);
  const name = board.querySelector(".board-name");
  deskMotion.play(name, [{transform:"translateY(3px)",opacity:.52}, {transform:"translateY(0)",opacity:1}],
    deskMotion.timing.durations.page);
  below.setSelectionRange(0, 0);
  editor = below;
  dismissed = false;
  updateLayout();
  renderHint();
  persistCurrentNote();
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
  persistCurrentNote();
  editor.focus({preventScroll: true});
  fitEditor(editor);
  renderHint();
}

// The answer belongs to the lesson UI. It never enters a student's Markdown,
// browser search, note preview or shared file, even if the disclosure is open.
function refreshPrediction(parts) {
  const index = parts.findIndex(part => part.diagram === "forces");
  const answer = index < 0 ? null : blocks.children[index + 1];
  const prior = blocks.querySelector("[data-prediction]");
  if (prior && prior !== answer) {
    delete prior.dataset.prediction;
    prior.placeholder = "Continue writing…";
  }
  if (answer && prior !== answer) {
    answer.dataset.prediction = "";
    answer.placeholder = "What happens to the moving trolley?";
  }
  practiceCheck.hidden = !answer?.value?.trim();
  if (practiceCheck.hidden) practiceCheck.open = false;
}

function showPage(key) {
  clearMacExport();
  ensureExampleRow(key);
  currentPage = key;
  notebook.dataset.note = key;
  dismissed = false;
  const page = pages[key];
  heading.textContent = displayTitle(page);
  notebook.querySelector("#desk-topic").textContent = page.topic || (page.personal ? "My notes" : "Study space");
  notebook.querySelector("#desk-kind").textContent = page.personal ? "This browser" : "Example note";
  heading.classList.toggle("sr-only", !!page.personal);
  titleInput.hidden = !page.personal;
  titleInput.value = page.personal ? page.title : "";
  reset.hidden = !!page.personal;
  deleteNote.hidden = !page.personal;
  notebook.classList.toggle("personal-page", !!page.personal);
  notebook.querySelector('label[for="demo-text"]').textContent = page.personal ? "Note text" : "Edit the sample note";
  const back = notebook.querySelector("#return-to-workspace");
  back.hidden = !pages[key].source;
  if (!back.hidden) {
    back.href = pages[key].source;
    back.textContent = pages[key].back;
  }
  const draft = drafts.get(key);
  drafts.delete(key);
  const content = draft ?? (page.personal ? page.parts.map((part, i) =>
    typeof part === "string" ? makeEditor(part, i === 0) : createInlineBoard(part, page.redoHistory?.[i])
  ) : [makeEditor(page.text, true)]);
  delete page.redoHistory;
  blocks.replaceChildren(...content);
  notebook.dispatchEvent(new CustomEvent("pagechange", {detail: {key}}));
  if (page.personal) blocks.firstElementChild.placeholder = "Start writing, or type /whiteboard to draw…";
  practiceCheck.open = false;
  practiceCheck.hidden = true;
  if (page.practice) refreshPrediction(page.parts);
  const position = page.position;
  editor = blocks.children[position?.index ?? 0] ?? blocks.firstElementChild;
  if (!editor.matches("textarea")) editor = blocks.firstElementChild;
  editor.setSelectionRange(position?.start ?? editor.value.length, position?.end ?? editor.value.length, position?.direction);
  for (const button of notebook.querySelectorAll("[data-page]")) {
    button.setAttribute("aria-pressed", String(button.dataset.page === key));
  }
  const activeRow = rail.querySelector('[aria-pressed="true"]');
  if (activeRow) {
    // Scroll only the library so switching pages never pulls the website away.
    const row = activeRow.getBoundingClientRect(), box = rail.getBoundingClientRect();
    const offset = (start, end, low, high) => start < low ? start - low : Math.max(0, end - high);
    rail.scrollBy(offset(row.left, row.right, box.left, box.right), offset(row.top, row.bottom, box.top, box.bottom));
  }
  updateLayout();
  if (position) editor.scrollTop = position.scrollTop;
  renderHint();
  showSaveState();
}

function switchPage(key) {
  if (currentPage === key) return;
  const leaving = pages[currentPage];
  const last = rail.querySelector('[data-page][aria-pressed="true"]');
  blocks.querySelector(".inking .board-surface")?.blur();
  leaving.position = {index: [...blocks.children].indexOf(editor), start: editor.selectionStart,
    end: editor.selectionEnd, direction: editor.selectionDirection, scrollTop: editor.scrollTop};
  if (leaving.personal) {
    leaving.redoHistory = Array.from(blocks.children, block => redoByBoard.get(block));
    if (blocks.querySelector(".inking")) persistCurrentNote();
  } else drafts.set(currentPage, [...blocks.children]);
  navigationCount++;
  showPage(key);
  rememberOpenNote(key);
  if (motionSetting.matches) return;
  // Only move the metadata. A pointer can target the pen surface and the
  // cursor immediately, even on the frame a note is first shown.
  const next = rail.querySelector('[data-page][aria-pressed="true"]');
  const dir = last && next && (last.compareDocumentPosition(next) & Node.DOCUMENT_POSITION_PRECEDING) ? -1 : 1;
  const {distance, durations} = deskMotion.timing;
  deskMotion.play(pageHeading,[
    {transform:"translateY(" + dir * distance.pageLift + "px)", opacity:.56},
    {transform:"translateY(0)",opacity:1}
  ],durations.page);
  if (next) deskMotion.play(next,[
    {opacity:.68,transform:"scale(.982)"},{opacity:1,transform:"scale(1)"}
  ],durations.settle);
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
    persistCurrentNote();
  }
  if (button.dataset.page && !button.disabled && button.dataset.page !== currentPage) {
    switchPage(button.dataset.page);
  }
  if (button.dataset.theme) {
    notebook.dataset.paper = button.dataset.theme;
    for (const option of notebook.querySelectorAll("[data-theme]")) {
      option.setAttribute("aria-pressed", String(option === button));
    }
  }
});

rail.addEventListener("keydown", event => {
  const button = event.target.closest("[data-page]");
  if (!button || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (event.key === "Enter" && currentPage === button.dataset.page) {
    event.preventDefault();
    editor.focus({preventScroll: true});
    return;
  }
  const steps = {ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1};
  if (!Object.hasOwn(steps, event.key)) return;
  event.preventDefault();
  const rows = [...rail.querySelectorAll("[data-page]:not([hidden]):enabled")];
  const next = rows[(rows.indexOf(button) + steps[event.key] + rows.length) % rows.length];
  switchPage(next.dataset.page);
  next.focus({preventScroll: true});
});

blocks.addEventListener("focusin", event => {
  if (!event.target.matches("textarea")) return;
  if (editor !== event.target) dismissed = false;
  editor = event.target;
  renderHint();
});
blocks.addEventListener("inkchange", event => {
  savedInk.delete(event.target);
  persistCurrentNote();
});
blocks.addEventListener("input", event => {
  if (!event.target.matches("textarea")) return;
  editor = event.target;
  dismissed = false;
  stopArrival();
  persistCurrentNote();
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
let measuredWidth = 0, fitFrame = 0;
if (window.ResizeObserver) {
  new ResizeObserver(([entry]) => {
    if (measuredWidth === entry.contentRect.width) return;
    measuredWidth = entry.contentRect.width;
    cancelAnimationFrame(fitFrame);
    if (measuredWidth > 0 && blocks.classList.contains("with-boards")) {
      fitFrame = requestAnimationFrame(fitVisibleEditors);
    }
  }).observe(blocks);
}
accept.addEventListener("click", insertSuggestion);
notebook.querySelector("#add-board").addEventListener("click", insertBoard);
reset.addEventListener("click", () => {
  drafts.delete(currentPage);
  delete pages[currentPage].position;
  delete pages[currentPage].emoji;
  delete pages[currentPage].cover;
  showPage(currentPage);
  editor.focus({preventScroll: true});
});

function createNote(title, parts, practice = false) {
  const key = "note-" + crypto.randomUUID();
  pages[key] = {personal: true, practice, created: Date.now(), title, parts, status: ""};
  updateLibraryRow(key);
  switchPage(key);
  persistCurrentNote();
  return key;
}

newNote.addEventListener("click", () => {
  createNote("", [""]);
  titleInput.focus({preventScroll: true});
});

function refreshPractice() {
  practiceNote.disabled = !!practiceKey && !pages[practiceKey];
  practiceNote.textContent = practiceKey ? "Resume practice" : "Start practice";
}

// The tutorial creates a separate, editable notebook page only on request.
// Its identity survives a rename. Replaying the lesson never resets a draft.
practiceNote.addEventListener("click", () => {
  document.querySelector("#mac-film")?.pause();
  if (practiceKey) {
    switchPage(practiceKey);
  } else {
    const diagram = {type: "whiteboard", diagram: "forces", pen: "blue", width: 3, strokes: []};
    practiceKey = createNote("Balanced forces", ["When forces balance, acceleration is zero.", diagram, ""], true);
    refreshPractice();
  }
  if (location.hash !== "#notebook") history.pushState(null, "", "#notebook");
  const target = blocks.querySelector(".board-surface") ?? editor;
  target.focus({preventScroll: true});
  target.scrollIntoView({block:"center", behavior:motionSetting.matches ? "instant" : "smooth"});
});

function setExpandLabel(label) {
  expandButton.setAttribute("aria-label", label);
  expandButton.title = label;
}

expandButton.addEventListener("click", () => {
  if (notebookWindow.open) {
    notebookWindow.close();
    return;
  }
  // Move the existing editor so its selection, ink and undo state stay intact.
  notebookWindow.append(paperStack);
  setExpandLabel("Collapse notebook");
  notebookWindow.showModal();
  expandButton.focus({preventScroll: true});
});
notebookWindow.addEventListener("close", () => {
  notebookWindow.before(paperStack);
  setExpandLabel("Expand notebook");
  if (notebookWindow.dataset.followDownload) {
    // The editor is back in the document now. Scrolling before the close
    // event can land one editor-height short after WebKit restores the page.
    location.hash = "download";
    const destination = document.querySelector("#download");
    destination.focus({preventScroll: true});
    destination.scrollIntoView({block: "start", behavior: motionSetting.matches ? "instant" : "smooth"});
  } else if (!notebookWindow.dataset.followMap) {
    expandButton.focus({preventScroll: true});
  }
  delete notebookWindow.dataset.followMap;
  delete notebookWindow.dataset.followDownload;
});
notebook.querySelector("#return-to-workspace").addEventListener("click", () => {
  if (notebookWindow.open) notebookWindow.close();
});

titleInput.addEventListener("input", () => {
  pages[currentPage].title = titleInput.value;
  heading.textContent = displayTitle(pages[currentPage]);
  stopArrival();
  persistCurrentNote();
});
titleInput.addEventListener("keydown", event => {
  if (event.key === "Enter" && !event.isComposing) {
    event.preventDefault();
    blocks.firstElementChild.focus();
  }
});

deleteNote.addEventListener("click", async () => {
  const key = currentPage, page = pages[key];
  if (!page.personal || !window.confirm('Delete “' + displayTitle(page) + '” from this browser?')) return;
  // Keep a disabled row until IndexedDB commits. A reload as soon as the
  // row vanishes must never bring back a partially deleted note.
  const rows = Array.from(personalList.querySelectorAll("[data-page]:enabled"));
  const index = rows.findIndex(button => button.dataset.page === key);
  if (index === -1) return;
  const row = rows[index], next = rows[index + 1] ?? rows[index - 1];
  switchPage(next?.dataset.page ?? "lab");
  row.disabled = true;
  row.setAttribute("aria-busy", "true");
  row.lastElementChild.textContent = "Deleting…";
  delete pages[key];
  if (key === practiceKey) refreshPractice();
  notebook.dispatchEvent(new Event("librarychange"));
  (next ?? newNote).focus({preventScroll: true});
  let preserved;
  try {
    if (library) preserved = await writePersonalNote(library, {id: key}, page.revision, true);
  } catch {
    // A failed transaction leaves the original intact. Restore its position
    // without changing focus or disturbing text entered on the next page.
    pages[key] = page;
    if (key === practiceKey) refreshPractice();
    page.status = "Couldn’t delete this note from browser storage";
    row.disabled = false;
    row.removeAttribute("aria-busy");
    updateLibraryRow(key);
    row.lastElementChild.textContent = "Couldn’t delete · Try again";
    notebook.dispatchEvent(new Event("librarychange"));
    return;
  }
  row.remove();
  if (key === practiceKey) {
    practiceKey = "";
    refreshPractice();
  }
  if (preserved) installRecord(preserved);
  notebook.querySelector("#personal-section").hidden = !personalList.childElementCount;
});
motionSetting.addEventListener("change", () => { if (motionSetting.matches) stopArrival(); });
window.addEventListener("pagehide", () => { if (blocks.querySelector(".inking")) persistCurrentNote(); });

function downloadPage(file, filename) {
  const url = URL.createObjectURL(file);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  notebook.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 30000);
}

// Freeze one page before loading the exporter. Switching pages during the
// download must never mix one note's title with another note's text or ink.
function macParts() {
  return [...blocks.children].map(block => {
    if (block.matches("textarea")) return block.value;
    let pointCount = 0;
    const strokes = Array.from(block.querySelectorAll(".board-lines polyline"), line => {
      pointCount += line.points.numberOfItems;
      if (pointCount > 300000) throw new RangeError("This board has too many pen points.");
      const points = new Float32Array(line.points.numberOfItems * 2);
      for (let i = 0; i < line.points.numberOfItems; i++) {
        const pt = line.points.getItem(i);
        points[2 * i] = pt.x;
        points[2 * i + 1] = pt.y;
      }
      return {points, width: Number(line.getAttribute("stroke-width")), pen: line.dataset.ink};
    });
    return {strokes, diagram: block.querySelector("[data-diagram]").value};
  });
}

// A prepared file belongs only to the visible, unchanged page. Release it on
// any edit and ignore late callbacks from a previous note or share sheet.
function clearMacExport() {
  activeExport = null;
  transfer.hidden = true;
  transferActions.hidden = true;
  shareZIP.hidden = true;
  shareZIP.disabled = false;
  shareStatus.textContent = "";
  macResult.textContent = "";
}

transfer.querySelector(".dismiss-transfer").addEventListener("click", () => {
  clearMacExport();
  saveMac.focus({preventScroll: true});
});

transferActions.querySelector("a").addEventListener("click", event => {
  if (notebookWindow.open && !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey) {
    event.preventDefault();
    notebookWindow.dataset.followDownload = "yes";
    notebookWindow.close();
  }
});

function offerFileShare(snapshot, zip, name) {
  // Some browsers can send text but reject file types such as ZIP. The
  // normal download must still work if file sharing is missing or restricted.
  if (!navigator.share || !navigator.canShare) return;
  try {
    const file = new File([zip], name, {type: "application/zip"});
    if (!navigator.canShare({files: [file]})) return;
    snapshot.file = file;
    shareZIP.hidden = false;
  } catch { /* The download is available independently of the share sheet. */ }
}

shareZIP.addEventListener("click", async () => {
  const snapshot = activeExport;
  if (!snapshot?.file || shareZIP.disabled) return;
  shareStatus.textContent = "";
  shareZIP.disabled = true;
  try {
    // Invoke the system picker only on the user's explicit share gesture.
    await navigator.share({files: [snapshot.file]});
  } catch (error) {
    if (activeExport === snapshot && error.name !== "AbortError") {
      shareStatus.textContent = "Couldn’t share the ZIP here. Send the file from Downloads instead.";
    }
  } finally {
    if (activeExport === snapshot) shareZIP.disabled = false;
  }
});

saveMac.addEventListener("click", async () => {
  clearMacExport();
  const snapshot = {};
  activeExport = snapshot;
  const title = displayTitle(pages[currentPage]);
  const name = Array.from(safeNoteFilename(title)).slice(0, 55).join("") + " - Aether.zip";
  const dark = notebook.dataset.paper === "ink";
  transfer.hidden = false;
  saveMac.disabled = true;
  macResult.textContent = "Preparing a copy of this note…";
  try {
    const parts = macParts();
    const {macNoteZip} = await import("./mac-note.js?v=1");
    const zip = await macNoteZip(title, parts, dark, boardDiagrams);
    downloadPage(zip, name);
    if (activeExport !== snapshot) return;
    macResult.textContent = "In Aether on your Mac, choose File → Import Notes and Files (⇧⌘I). " +
      "Select “" + name + "” or the whole unzipped folder. You can also drag it onto All Notes.";
    transferActions.hidden = false;
    offerFileShare(snapshot, zip, name);
    transfer.scrollIntoView({block: "nearest", behavior: "instant"});
  } catch (error) {
    if (activeExport !== snapshot) return;
    macResult.textContent = (error instanceof RangeError ? error.message : "Couldn’t prepare the Mac ZIP.") +
      " Your page is still here. Try the regular Markdown download.";
  } finally {
    saveMac.disabled = false;
  }
});

save.addEventListener("click", async () => {
  const title = displayTitle(pages[currentPage]);
  const stem = safeNoteFilename(title);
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
  let filename = stem + ".md";
  if (files.length) {
    save.disabled = true;
    try {
      const {downloadZip} = await import("./assets/client-zip-2.5.0/index.js");
      file = await downloadZip([{name: filename, input: markdown}, ...files]).blob();
      filename = stem + ".zip";
    } catch {
      hint.parentElement.hidden = false;
      hint.textContent = "The drawings could not be packaged. Your page is still here. Try saving again.";
      return;
    } finally {
      save.disabled = false;
    }
  }
  downloadPage(file, filename);
});

for (const control of notebook.querySelectorAll("[data-demo-control]")) control.hidden = false;
showPage(currentPage);
loadLibrary();
