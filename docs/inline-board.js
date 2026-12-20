const redoByBoard = new WeakMap();

function isSavedBoard(value) {
  if (Array.isArray(value)) return value.every(points => typeof points === "string");
  return value?.type === "whiteboard" && Array.isArray(value.strokes) &&
    value.strokes.every(stroke => typeof stroke?.points === "string");
}

function readStroke(line) {
  return {points: line.getAttribute("points"), pen: line.dataset.ink, width: Number(line.getAttribute("stroke-width"))};
}

// A single set of primitives feeds the browser, SVG snapshots and editable
// Velin files. The student's ink always sits above the guide in the same space.
const boardDiagrams = new Map([
  ["forces", {
    description: "A trolley with equal and opposite arrows for push and drag, and for support and weight.",
    draw({shape, label}) {
      shape("rectangle", 232, 99, 368, 181);
      shape("arrow", 300, 96, 300, 18, "green");
      shape("arrow", 300, 184, 300, 262, "coral");
      shape("arrow", 373, 140, 543, 140, "blue");
      shape("arrow", 227, 140, 57, 140);
      label("Support", 326, 52, "start");
      label("Weight", 326, 246, "start");
      label("Drag", 143, 121);
      label("Push", 457, 121);
    }
  }],
  ["graph", {
    description: "A blank grid with labelled horizontal x and vertical y axes.",
    draw({shape, label}) {
      for (let x = 110; x < 551; x += 40) shape("line", x, 30, x, 230, "paper", 1.5, .21);
      for (let y = 30; y < 230; y += 40) shape("line", 70, y, 550, y, "paper", 1.5, .21);
      shape("arrow", 70, 230, 70, 14, "blue");
      shape("arrow", 70, 230, 570, 230, "blue");
      label("x", 567, 266);
      label("y", 40, 33);
      label("0", 54, 256);
    }
  }],
  ["beam", {
    description: "A beam on a pin and roller support with a single downward load at the centre.",
    draw({shape, label}) {
      shape("rectangle", 68, 116, 532, 140);
      shape("arrow", 300, 26, 300, 106, "coral");
      for (const x of [100, 500]) {
        shape("triangle", x - 28, 143, x + 28, 188, "blue");
        const y = x === 100 ? 194 : 210;
        shape("line", x - 36, y, x + 36, y, "blue");
      }
      for (const x of [483, 500, 517]) shape("ellipse", x - 7, 192, x + 7, 206, "blue", 2.5);
      label("Load", 324, 56, "start");
      label("Pin", 100, 239);
      label("Roller", 500, 239);
    }
  }]
]);

beamStudy.register(boardDiagrams);

function boardShapePath(kind, x, y, endX, endY) {
  const segment = "M" + x + " " + y + "L" + endX + " " + endY;
  switch (kind) {
    case "line": return segment;
    case "rectangle": return "M" + x + " " + y + "H" + endX + "V" + endY + "H" + x + "Z";
    case "triangle": return "M" + (x + endX) / 2 + " " + y + "L" + x + " " + endY + "H" + endX + "Z";
    case "ellipse": {
      const rx = (endX - x) / 2, ry = (endY - y) / 2;
      const arc = "a" + rx + " " + ry + " 0 1 0 ";
      return "M" + x + " " + (y + ry) + arc + (2 * rx) + " 0" + arc + (-2 * rx) + " 0Z";
    }
    case "arrow": {
      const len = Math.hypot(endX - x, endY - y);
      const dx = (endX - x) / len, dy = (endY - y) / len;
      const wing = side => [endX - 16 * dx + side * dy, endY - 16 * dy - side * dx].join(" ");
      return segment + "M" + wing(-10) + "L" + endX + " " + endY + "L" + wing(10);
    }
    default: throw new Error("Unknown diagram shape");
  }
}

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
  function shape(kind, x, y, endX, endY, ink = "paper", size = 4, opacity = 1) {
    const d = boardShapePath(kind, x, y, endX, endY);
    add("path", {d, fill:"none", "data-ink":ink, "stroke-width":size,
      "stroke-linecap":"round", "stroke-linejoin":"round", opacity});
  }
  function label(text, x, y, anchor = "middle") {
    add("text", {x, y, "font-size":22, "font-family":"system-ui, sans-serif",
      "font-weight":550, "text-anchor":anchor}).textContent = text;
  }
  diagram.draw({shape, label});
  return group;
}

function snapshotBoard(board) {
  return {type: "whiteboard", pen: board.querySelector(".board-nib").dataset.ink,
    width: Number(board.querySelector("[data-pen-width]").value),
    diagram: board.querySelector("[data-diagram]").value,
    strokes: Array.from(board.querySelectorAll(".board-lines polyline"), readStroke)};
}

// The palette is a secondary path. Ordinary colour and width controls still
// work on constrained browsers. Create the dialog only when a student asks.
const penRecipes = [
  ["Line", "paper", 1.5], ["Label", "blue", 3], ["Title", "blue", 6],
  ["Mark", "coral", 6], ["Edit", "coral", 1.5], ["Check", "green", 3]
];
function penWheel(trigger, active, apply) {
  const board = trigger.closest(".inline-board");
  const dialog = document.createElement("dialog");
  dialog.className = "pen-wheel";
  dialog.setAttribute("aria-label","Pen presets");
  const wheel = document.createElement("div");
  wheel.className = "wheel-options";
  const done = document.createElement("button");
  done.type = "button";
  done.className = "wheel-close";
  done.textContent = "Close";
  done.addEventListener("click", () => dialog.close());
  const choices = penRecipes.map(([name, ink, size], i) => {
    const choice = document.createElement("button");
    const line = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    line.setAttribute("viewBox","0 0 48 20");
    line.setAttribute("aria-hidden","true");
    const path = document.createElementNS(line.namespaceURI,"path");
    path.setAttribute("d","M4 13 C18 -4 28 24 44 6");
    path.setAttribute("stroke-linecap","round");
    path.setAttribute("stroke-width",size);
    path.setAttribute("fill","none");
    line.append(path);
    choice.type = "button";
    choice.dataset.recipe = name;
    const swatch = board.querySelector('.board-palette [data-ink="'+ink+'"]');
    choice.setAttribute("aria-label", name + ", " + swatch.title + ", " +
      ({1.5:"fine",3:"medium",6:"bold"})[size]);
    choice.title = choice.getAttribute("aria-label");
    choice.style.setProperty("--swatch",ink === "paper" ? "var(--pen)" : "var(--"+ink+"-ink)");
    choice.style.setProperty("--x", (Math.sin(i*Math.PI/3)*34).toFixed(3) + "%");
    choice.style.setProperty("--y", (-Math.cos(i*Math.PI/3)*34).toFixed(3) + "%");
    const selected = ink === active.ink && size === active.size;
    choice.setAttribute("aria-pressed",String(selected));
    if (selected) choice.autofocus = true;
    choice.append(line,name);
    choice.addEventListener("click",() => {
      dialog.close();
      if (!selected) apply(ink,size);
    });
    wheel.append(choice);
    return choice;
  });
  wheel.append(done);
  dialog.append(wheel);
  dialog.addEventListener("click", e => {
    if (e.target !== dialog) return;
    const r = dialog.getBoundingClientRect();
    if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dialog.close();
  });
  dialog.addEventListener("keydown", e => {
    if (!["ArrowUp","ArrowDown","ArrowLeft","ArrowRight"].includes(e.key)) return;
    const index = choices.indexOf(document.activeElement);
    const by = e.key === "ArrowUp" || e.key === "ArrowLeft" ? -1 : 1;
    e.preventDefault();
    choices[index < 0 ? 0 : (index+by+choices.length)%choices.length].focus();
  });
  dialog.addEventListener("close", () => {
    deskMotion.finish(wheel);
    dialog.remove();
    if (!document.querySelector("dialog.pen-wheel[open]") && trigger.isConnected &&
        (document.activeElement === document.body || document.activeElement === trigger)) {
      trigger.focus({preventScroll:true});
    }
  }, {once:true});
  board.append(dialog);
  // WebKit can leave focus on the expand button after a pointer press.
  // Give the nested dialog a stable opener for Escape and VoiceOver.
  trigger.focus({preventScroll:true});
  dialog.showModal();
  // Keep every hit area stationary. Animate just the stroke samples.
  for (const choice of choices) {
    deskMotion.play(choice.firstChild, [{transform:"scale(.76)",opacity:.48},
      {transform:"scale(1.04)",offset:.7},{transform:"scale(1)",opacity:1}],
      deskMotion.timing.durations.settle);
  }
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
    const title = boardDiagrams.get(key)?.name;
    if (title && !Array.from(select.options).some(option => option.value === key)) {
      select.add(new Option(title, key));
    }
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
  const picker = board.querySelector(".pen-presets");
  if (window.HTMLDialogElement?.prototype.showModal) {
    picker.hidden = false;
    picker.addEventListener("click", () => {
      finish();
      penWheel(picker, {ink:nib.dataset.ink, size:Number(width.value)}, (ink, size) => {
        applyPen(ink, size);
        changed();
      });
    });
  }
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
    const mark = (forward ? redo : undo).querySelector("svg");
    deskMotion.finish((forward ? undo : redo).querySelector("svg"));
    const turn = forward ? 1 : -1;
    deskMotion.play(mark, [
      {transform:"rotate(0)"}, {transform:"rotate(" + 22 * turn + "deg)", offset:0.42},
      {transform:"rotate(0)"}
    ], deskMotion.timing.durations.settle);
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

// Copy the paper, diagram and ink without the pointer or editing controls.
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
