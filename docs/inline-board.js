const redoByBoard = new WeakMap();

function isSavedBoard(value) {
  if (Array.isArray(value)) return value.every(points => typeof points === "string");
  return value?.type === "whiteboard" && Array.isArray(value.strokes) &&
    value.strokes.every(stroke => typeof stroke?.points === "string");
}

function readStroke(line) {
  return {points: line.getAttribute("points"), pen: line.dataset.ink, width: Number(line.getAttribute("stroke-width"))};
}

// The diagram is an independent guide layer. Replacing it never rewrites the
// student's strokes. Persist only a known key and recreate the shapes locally.
const boardDiagrams = new Map([
  ["forces", {
    description: "A trolley with equal and opposite arrows for push and drag, and for support and weight.",
    draw({path, label}) {
      path("M232 99 H368 V181 H232 Z");
      path("M300 96 V18 M290 34 L300 18 L310 34", "green");
      path("M300 184 V262 M290 246 L300 262 L310 246", "coral");
      path("M373 140 H543 M526 130 L543 140 L526 150", "blue");
      path("M227 140 H57 M74 130 L57 140 L74 150");
      label("Support", 326, 52, "start");
      label("Weight", 326, 246, "start");
      label("Drag", 143, 121);
      label("Push", 457, 121);
    }
  }],
  ["graph", {
    description: "A blank grid with labelled horizontal x and vertical y axes.",
    draw({path, label}) {
      for (let x = 110; x < 551; x += 40) path("M" + x + " 30 v200", "paper", 1.5, .21);
      for (let y = 30; y < 230; y += 40) path("M70 " + y + " h480", "paper", 1.5, .21);
      path("M70 14 V230 H570 M60 30 L70 14 L80 30 M554 220 L570 230 L554 240", "blue");
      label("x", 567, 266);
      label("y", 40, 33);
      label("0", 54, 256);
    }
  }],
  ["beam", {
    description: "A beam on a pin and roller support with a single downward load at the centre.",
    draw({path, label}) {
      path("M68 116 H532 V140 H68 Z");
      path("M300 26 V106 M289 89 L300 106 L311 89", "coral");
      path("M100 143 L72 188 H128 Z M64 194 H136", "blue");
      path("M500 143 L472 188 H528 Z M464 210 H536", "blue");
      for (const x of [483, 500, 517]) path("M" + x + " 192 a7 7 0 1 1 -.01 0", "blue", 2.5);
      label("Load", 324, 56, "start");
      label("Pin", 100, 239);
      label("Roller", 500, 239);
    }
  }]
]);

function makeBoardGuide(board, key) {
  const diagram = boardDiagrams.get(key);
  if (!diagram) return null;
  const surface = board.querySelector(".board-surface");
  const group = document.createElementNS(surface.namespaceURI, "g");
  group.setAttribute("pointer-events", "none");
  const add = (tag, attributes) => {
    const element = document.createElementNS(surface.namespaceURI, tag);
    for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
    group.append(element);
    return element;
  };
  function path(d, ink = "paper", size = 4, opacity = 1) {
    add("path", {d, fill:"none", "data-ink":ink, "stroke-width":size,
      "stroke-linecap":"round", "stroke-linejoin":"round", opacity});
  }
  function label(text, x, y, anchor = "middle") {
    add("text", {x, y, "font-size":22, "font-family":"system-ui, sans-serif",
      "font-weight":550, "text-anchor":anchor}).textContent = text;
  }
  diagram.draw({path, label});
  return group;
}

function snapshotBoard(board) {
  return {type: "whiteboard", pen: board.querySelector(".board-nib").dataset.ink,
    width: Number(board.querySelector("[data-pen-width]").value),
    diagram: board.querySelector("[data-diagram]").value,
    strokes: Array.from(board.querySelectorAll(".board-lines polyline"), readStroke)};
}

function createInlineBoard(saved = [], redoStack = []) {
  const board = document.querySelector("#inline-board-template").content.firstElementChild.cloneNode(true);
  const surface = board.querySelector(".board-surface");
  const lines = board.querySelector(".board-lines");
  const nib = board.querySelector(".board-nib");
  const select = board.querySelector("[data-diagram]");
  const summary = surface.getAttribute("aria-label");
  const undo = board.querySelector("[data-undo]");
  const remove = board.querySelector("[data-remove-board]");
  const help = board.querySelector(".board-help");
  const redo = board.querySelector("[data-redo]");
  const palette = board.querySelector(".board-palette");
  const pens = [...palette.querySelectorAll("[data-ink]")];
  const width = board.querySelector("[data-pen-width]");
  const safePen = name => pens.some(pen => pen.dataset.ink === name) ? name : "paper";
  const safeWidth = size => [1.5, 3, 6].includes(size) ? size : 3;
  redoByBoard.set(board, redoStack);
  let stroke = null;
  let x = 300, y = 140;
  let toolLabel;

  function applyPen(pen, size) {
    nib.dataset.ink = safePen(pen);
    width.value = String(safeWidth(size));
    nib.setAttribute("r", 3 + Number(width.value) / 2);
    for (const item of pens) {
      const active = item.dataset.ink === nib.dataset.ink;
      item.setAttribute("aria-pressed", String(active));
      if (active) toolLabel = item.title + " · " + width.selectedOptions[0].text;
    }
    help.textContent = toolLabel;
  }

  function appendLine({points, pen, width: size}) {
    const line = document.createElementNS(surface.namespaceURI, "polyline");
    line.dataset.ink = safePen(pen);
    line.setAttribute("stroke-width", safeWidth(size));
    if (points) line.setAttribute("points", points);
    lines.append(line);
    return line;
  }

  function showGuide(key) {
    select.value = boardDiagrams.has(key) ? key : "";
    surface.querySelector(".board-guide")?.remove();
    const guide = makeBoardGuide(board, select.value);
    surface.setAttribute("aria-label", summary);
    if (!guide) return;
    guide.classList.add("board-guide");
    lines.before(guide);
    surface.setAttribute("aria-label", summary + ". " + boardDiagrams.get(key).description);
  }
  showGuide(saved.diagram);
  select.addEventListener("change", () => {
    showGuide(select.value);
    syncHistory();
    changed();
  });

  function syncHistory() {
    undo.disabled = !lines.childElementCount;
    redo.disabled = !redoStack.length;
    remove.hidden = !!lines.childElementCount || !!select.value;
  }

  function changed() {
    board.dispatchEvent(new Event("inkchange", {bubbles: true}));
  }

  // The first release stored one points string per stroke and used the paper pen.
  const strokes = Array.isArray(saved) ? saved.map(points => ({points})) : saved.strokes;
  for (const record of strokes) appendLine(record);
  applyPen(saved.pen, saved.width);
  syncHistory();
  palette.addEventListener("click", event => {
    const pen = event.target.closest("button[data-ink]");
    if (!pen || pen.dataset.ink === nib.dataset.ink) return;
    applyPen(pen.dataset.ink, Number(width.value));
    changed();
  });
  width.addEventListener("change", () => {
    applyPen(nib.dataset.ink, Number(width.value));
    changed();
  });

  function position(point) {
    x = point.x;
    y = point.y;
    nib.setAttribute("cx", x);
    nib.setAttribute("cy", y);
  }

  function appendPoint(px, py) {
    const point = surface.createSVGPoint();
    point.x = Math.round(px * 10) / 10;
    point.y = Math.round(py * 10) / 10;
    stroke.points.appendItem(point);
  }

  function begin(point) {
    position(point);
    stroke = appendLine({pen: nib.dataset.ink, width: Number(width.value)});
    redoStack.length = 0;
    appendPoint(x, y);
    appendPoint(x + .1, y); // A single tap leaves a visible round dot.
    syncHistory();
    board.classList.add("inking");
  }

  function move(point) {
    if (point.x === x && point.y === y) return;
    position(point);
    if (stroke) appendPoint(x, y);
  }

  function finish() {
    if (!stroke) return;
    stroke = null;
    board.classList.remove("inking");
    changed();
  }

  function writeBelow() {
    const below = board.nextElementSibling;
    if (below) below.focus();
  }

  trackInkPointer(surface, {
    useCoalesced: true,
    start(point) {
      surface.focus({preventScroll: true});
      begin(point);
    },
    move,
    end(event) {
      finish();
      // A mouse user can type immediately. On touch, let the writer summon
      // the software keyboard when they finish the whole sketch.
      if (event.pointerType === "mouse") board.nextElementSibling?.focus({preventScroll: true});
    },
    cancel: finish,
  });

  surface.addEventListener("keydown", event => {
    if (event.altKey || event.ctrlKey || event.metaKey || event.isComposing) return;
    const step = event.shiftKey ? 25 : 8;
    const directions = {ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step]};
    if (event.key === "Enter") {
      event.preventDefault();
      writeBelow();
    } else if (event.key === " ") {
      event.preventDefault();
      if (!event.repeat) {
        if (stroke) finish();
        else begin({x, y});
      }
    } else if (Object.hasOwn(directions, event.key)) {
      event.preventDefault();
      const [dx, dy] = directions[event.key];
      move({x: Math.min(600, Math.max(0, x + dx)), y: Math.min(280, Math.max(0, y + dy))});
    }
  });
  surface.addEventListener("focus", () => {
    if (surface.matches(":focus-visible")) help.textContent = "Space toggles ink · arrows move";
  });
  surface.addEventListener("blur", () => { finish(); help.textContent = toolLabel; });
  function stepHistory(forward) {
    finish();
    if (forward) {
      if (!redoStack.length) return;
      appendLine(redoStack.pop());
    } else {
      const last = lines.lastElementChild;
      if (!last) return;
      redoStack.push(readStroke(last));
      last.remove();
    }
    const focused = document.activeElement;
    syncHistory();
    if (focused === undo && undo.disabled) redo.focus({preventScroll: true});
    if (focused === redo && redo.disabled) undo.focus({preventScroll: true});
    changed();
  }

  undo.addEventListener("click", () => stepHistory(false));
  redo.addEventListener("click", () => stepHistory(true));
  // Scope shortcuts to the drawing surface so typing keeps the browser's own undo.
  surface.addEventListener("keydown", event => {
    if (!(event.metaKey || event.ctrlKey) || event.altKey || event.isComposing) return;
    const key = event.key.toLowerCase();
    if (key !== "z" && !(key === "y" && event.ctrlKey && !event.shiftKey)) return;
    event.preventDefault();
    stepHistory(event.shiftKey || key === "y");
  });
  board.querySelector("[data-write]").addEventListener("click", writeBelow);
  return board;
}

// Include the diagram and ink, without the cursor or editing controls.
// so the drawing stays legible in a light or dark Markdown viewer.
function exportInlineBoard(board) {
  const surface = board.querySelector(".board-surface");
  const svg = document.createElementNS(surface.namespaceURI, "svg");
  svg.setAttribute("viewBox", surface.getAttribute("viewBox"));
  svg.setAttribute("width", "600");
  svg.setAttribute("height", "280");
  const background = document.createElementNS(svg.namespaceURI, "rect");
  background.setAttribute("width", "100%");
  background.setAttribute("height", "100%");
  background.setAttribute("fill", getComputedStyle(surface).backgroundColor);
  const original = surface.querySelector(".board-lines");
  const lines = original.cloneNode(false);
  lines.removeAttribute("class");
  lines.setAttribute("stroke", getComputedStyle(surface).color);
  for (const line of original.children) {
    const copy = line.cloneNode(false);
    copy.removeAttribute("data-ink");
    copy.setAttribute("stroke", getComputedStyle(line).stroke);
    lines.append(copy);
  }
  svg.append(background);
  const guide = surface.querySelector(".board-guide");
  if (guide) {
    const layer = document.createElementNS(svg.namespaceURI, "g");
    const title = document.createElementNS(svg.namespaceURI, "title");
    title.textContent = boardDiagrams.get(board.querySelector("[data-diagram]").value).description;
    svg.prepend(title);
    for (const source of guide.children) {
      const copy = source.cloneNode(true);
      const color = source.localName === "text" ? "fill" : "stroke";
      copy.setAttribute(color, getComputedStyle(source)[color]);
      copy.removeAttribute("data-ink");
      layer.append(copy);
    }
    svg.append(layer);
  }
  svg.append(lines);
  return new XMLSerializer().serializeToString(svg);
}
