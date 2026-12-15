import {downloadZip} from "./assets/client-zip-2.5.0/index.js";

// TextBundle-style ZIP. The Mac importer accepts either the archive or the
// unpacked folder. All members have fixed relative paths, independent of titles.
const inlineLimit = 16 * 1024 * 1024;
const palette = new Map([
  ["paper", [.14, .20, .28]], ["green", [.06, .55, .49]],
  ["blue", [.16, .39, .85]], ["coral", [.83, .23, .26]]
]);

// The 600 × 280 browser surface maps exactly onto a Velin page at 2×.
// Velin stores timestamps relative to 1 Jan 2001, in seconds.
function point(x, y) {
  if (!Number.isFinite(x) || !Number.isFinite(y) || Math.abs(x) > 601 || Math.abs(y) > 281) {
    throw new RangeError("A pen point is outside this drawing.");
  }
  return {x: Math.round(x * 20) / 10, y: Math.round(y * 20) / 10, pressure: 1, tiltX: 0, tiltY: 0};
}

function velinFile(board, title, dark, diagrams) {
  const created = Date.now() / 1000 - 978307200;
  const elements = [];
  function add(kind, points, pen, width, opacity = 1, text = "") {
    const [r, g, b] = palette.get(pen) ?? palette.get("paper");
    // Exact palette swatches adapt when the Mac user switches paper.
    const color = opacity < 1 && dark ? {r:.9, g:.96, b:1, a:opacity} : {r, g, b, a:opacity};
    elements.push({
      id: crypto.randomUUID(), kind, points, color, width: width * 2, pen: "Technical Fineliner",
      text, fontSize: 44, dash: "Solid", fill: false, rotation: 0, locked: false
    });
  }
  const guide = diagrams.get(board.diagram);
  if (guide) {
    guide.draw({
      shape(kind, x1, y1, x2, y2, pen = "paper", width = 4, opacity = 1) {
        add(kind, [point(x1, y1), point(x2, y2)], pen, width, opacity);
      },
      label(text, x, y, align = "middle") {
        // SVG positions a label by baseline. Velin expects its top-left corner.
        const start = align === "middle" ? x - 5.7 * text.length : x;
        add("text", [point(start, y - 21)], "paper", 1.5, 1, text);
      }
    });
  }
  let total = 0;
  for (const stroke of board.strokes) {
    // Bound the conversion before allocating a large array of InkPoint objects.
    total += stroke.points.length / 2;
    if (total > 300000 || elements.length >= 50000) throw new RangeError("This board has too many strokes.");
    const points = [];
    for (let index = 0; index < stroke.points.length; index += 2) {
      points.push(point(stroke.points[index], stroke.points[index + 1]));
    }
    if (!points.length) throw new RangeError("A pen stroke is empty.");
    add("stroke", points, stroke.pen, [1.5, 3, 6].includes(stroke.width) ? stroke.width : 3);
  }
  const file = new Blob([JSON.stringify({
    version: 1, id: crypto.randomUUID(), title, created, modified: created,
    background: dark ? "Dark board" : "Plain",
    width: 1200, height: 560, gridSpacing: 30, pointsPerMM: 4, scaleDenominator: 1,
    elements, notes: "", notionURL: "", whiteboardURL: "", folder: "General"
  })], {type:"application/json"});
  if (file.size > inlineLimit) throw new RangeError("The drawing exceeds the Mac editor’s 16 MB limit.");
  return file;
}

export async function macNoteZip(title, parts, dark, diagrams) {
  const files = [];
  let totalSize = 0;
  const body = parts.map(part => {
    if (typeof part === "string") return part;
    const number = files.length + 1;
    const name = "_assets/Whiteboards/board-" + number + ".engboard";
    const file = velinFile(part, title + " · " + number, dark, diagrams);
    totalSize += file.size;
    if (totalSize > 220 * 1024 * 1024 || number > 4094) throw new RangeError("Too many drawings in one note.");
    files.push({name, input: file});
    return "[Whiteboard](<" + name + ">)";
  });
  const markdown = new Blob(["# " + title + "\n\n" + body.join("\n\n") + "\n"], {type:"text/markdown"});
  if (markdown.size > inlineLimit) throw new RangeError("This note exceeds the Mac editor’s 16 MB limit.");
  const info = JSON.stringify({version: 2, type: "net.daringfireball.markdown",
    creatorIdentifier: "local.aetheromni.notes", "local.aetheromni.notes": {format: 1, boards: files.length}});
  return downloadZip([{name: "text.md", input: markdown}, {name: "info.json", input: info}, ...files]).blob();
}
