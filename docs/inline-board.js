function createInlineBoard(savedStrokes = []) {
  const board = document.querySelector("#inline-board-template").content.firstElementChild.cloneNode(true);
  const surface = board.querySelector(".board-surface");
  const lines = board.querySelector(".board-lines");
  const nib = board.querySelector(".board-nib");
  const undo = board.querySelector("[data-undo]");
  const remove = board.querySelector("[data-remove-board]");
  const help = board.querySelector(".board-help");
  for (const points of savedStrokes) {
    const line = document.createElementNS(surface.namespaceURI, "polyline");
    line.setAttribute("points", points);
    lines.append(line);
  }
  undo.disabled = undo.hidden = !lines.childElementCount;
  remove.hidden = !undo.hidden;
  let stroke = null;
  let x = 300, y = 140;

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
    stroke = document.createElementNS(surface.namespaceURI, "polyline");
    lines.append(stroke);
    appendPoint(x, y);
    appendPoint(x + .1, y); // A single tap leaves a visible round dot.
    undo.disabled = undo.hidden = false;
    remove.hidden = true;
    board.classList.add("inking");
  }

  function move(point) {
    if (point.x === x && point.y === y) return;
    position(point);
    if (stroke) appendPoint(x, y);
  }

  function finish() {
    if (stroke) board.dispatchEvent(new Event("inkchange", {bubbles: true}));
    stroke = null;
    board.classList.remove("inking");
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
  surface.addEventListener("blur", () => { finish(); help.textContent = "Draw here"; });
  undo.addEventListener("click", () => {
    finish();
    lines.lastElementChild?.remove();
    board.dispatchEvent(new Event("inkchange", {bubbles: true}));
    undo.disabled = undo.hidden = !lines.childElementCount;
    remove.hidden = !undo.hidden;
    if (undo.hidden) remove.focus({preventScroll: true});
  });
  board.querySelector("[data-write]").addEventListener("click", writeBelow);
  return board;
}

// Only ink goes in the attachment. Give it its own paper and pen colours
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
  const lines = surface.querySelector(".board-lines").cloneNode(true);
  lines.removeAttribute("class");
  lines.setAttribute("stroke", getComputedStyle(surface).color);
  svg.append(background, lines);
  return new XMLSerializer().serializeToString(svg);
}
