// A projection of the current plain-text page, never a second task store.
// Keep indices in UTF-16 so setRangeText and a Markdown label with emoji agree.
const notebookSyntax = (() => {
  const marker = /^([ \t]*(?:[-*+]|\d+[.)])[ \t]+\[)([ xX])\](?:[ \t]+(.*)|$)/;
  function* prose(parts) {
    let fence = "";
    for (const [index, text] of parts.entries()) {
      for (const match of text.matchAll(/[^\r\n]+/g)) {
        const line = match[0];
        const edge = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
        if (fence) {
          if (edge?.[1].startsWith(fence) && !edge[2].trim()) fence = "";
          continue;
        }
        if (edge) { fence = edge[1]; continue; }
        yield {index, offset: match.index, line};
      }
    }
  }
  function collect(parts) {
    const entries = [];
    for (const {index, offset, line} of prose(parts)) {
      const hit = marker.exec(line);
      if (hit) entries.push({index, at:offset + hit[1].length, checked:hit[2] !== " ",
                             title: hit[3]?.trim() || "Untitled task"});
    }
    return entries;
  }
  return {prose, collect, marker};
})();

(() => {
  const tray = notebook.querySelector("#note-tasks");
  const count = tray.querySelector(".task-total");
  const track = tray.querySelector(".studio-meter i");
  const more = tray.querySelector(".more-tasks"), list = tray.querySelector(".task-lines");
  const notice = tray.querySelector(".task-update");
  const batch = 50;
  let limit = batch, cached = [], source = [], previous = null, timer, composing = false;
  let version = "";
  const texts = () => [...blocks.children].map(field => field.matches("textarea") ? field.value : "");
  function updateTotals(pulse) {
    const done = cached.reduce((sum, item) => sum + Number(item.checked), 0);
    const fraction = done / Math.max(1, cached.length);
    deskMotion.roll(count, done + " of " + cached.length, done - previous, !pulse);
    track.style.transform = "scaleX("+fraction+")";
    if (pulse) notice.textContent = count.textContent + " tasks complete";
    previous = done;
  }
  function toggle(pos, button) {
    const item = cached[pos];
    const field = blocks.children[item?.index];
    // A late click, pasted text or keyboard composition can move the marker.
    // Check the complete source including any fence above this paragraph.
    const live = texts();
    if (composing || version !== currentPage || !field?.matches("textarea") || field.readOnly ||
        live.length !== source.length || live.some((t,i) => t !== source[i])) {
      if (!composing) refresh();
      notice.textContent = "Your note changed. Check the tasks and try again.";
      return;
    }
    const at = item.at;
    const start = field.selectionStart, end = field.selectionEnd, dir = field.selectionDirection;
    const scroll = field.scrollTop;
    field.setRangeText(item.checked ? " " : "x", at, at + 1, "preserve");
    field.setSelectionRange(start, end, dir);
    field.scrollTop = scroll;
    source[item.index] = field.value;
    item.checked = !item.checked;
    button.setAttribute("aria-checked", String(item.checked));
    updateTotals(true);
    const icon = button.querySelector("i");
    deskMotion.play(icon, [{transform:"scale(.86)"}, {transform:"scale(1.13)",offset:.42},
                            {transform:"scale(1)"}],deskMotion.timing.durations.settle);
    // Keep the last active editing block for Insert and the slash palette.
    persistCurrentNote();
    renderHint();
    notebook.dispatchEvent(new Event("librarychange"));
  }
  function render() {
    list.replaceChildren();
    if (!tray.open || tray.hidden) return;
    const frag = document.createDocumentFragment();
    cached.slice(0,limit).forEach((item,pos) => {
      const button = document.createElement("button");
      button.type = "button";
      button.setAttribute("role","checkbox");
      button.setAttribute("aria-checked",String(item.checked));
      const icon = document.createElement("i"), name = document.createElement("span");
      icon.setAttribute("aria-hidden","true");
      name.textContent = item.title;
      button.append(icon,name);
      button.addEventListener("click",() => toggle(pos,button));
      frag.append(button);
    });
    list.append(frag);
    more.hidden = cached.length <= limit;
  }
  function refresh() {
    clearTimeout(timer);
    if (composing) return;
    const next = texts();
    if (version === currentPage && next.length === source.length && next.every((t,i) => source[i] === t)) return;
    if (version !== currentPage) {
      version = currentPage;
      previous = null;
      limit = batch;
      tray.open = false;
      notice.textContent = "";
    }
    source = next;
    cached = notebookSyntax.collect(source);
    tray.hidden = cached.length === 0;
    if (tray.hidden) tray.open = false;
    updateTotals(false);
    render();
  }
  function later(event) {
    if (event?.target && !event.target.matches("textarea")) return;
    clearTimeout(timer);
    if (!composing) timer = setTimeout(refresh,deskMotion.timing.durations.press);
  }
  blocks.addEventListener("input", later);
  blocks.addEventListener("compositionstart", () => { composing = true; clearTimeout(timer); });
  blocks.addEventListener("compositionend", () => { composing = false; later(); });
  notebook.addEventListener("pagechange", () => { composing = false; refresh(); });
  // Structural changes only, including /whiteboard splitting one field in two.
  // Never listen to strokes, SVG mutations or the caret.
  new MutationObserver(() => later()).observe(blocks,{childList:true});
  tray.addEventListener("toggle", () => {
    if (!tray.open) return;
    refresh();
    render();
    deskMotion.play(list,[{opacity:.58},{opacity:1}],deskMotion.timing.durations.page);
  });
  more.addEventListener("click", () => {
    const focus = limit;
    limit += batch;
    render();
    list.children[focus]?.focus();
  });
  refresh();
})();
