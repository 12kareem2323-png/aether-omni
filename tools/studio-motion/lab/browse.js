const $ = s => document.querySelector(s);
const query = $("input"), modal = $("dialog"), only = $("#only");
for (const key of ["verdict","runtime"]) {
  for (const value of new Set(tools.map(t => t[key]))) $("#"+key).add(new Option(value,value));
}
const visible = ({verdict,runtime,adapter,...item}) =>
  (!$("#verdict").value || verdict === $("#verdict").value) &&
  (!$("#runtime").value || runtime === $("#runtime").value) &&
  (only.getAttribute("aria-pressed") === "false" || adapter) &&
  query.value.trim().toLowerCase().split(/\s+/).every(word =>
    [verdict,runtime,...Object.values(item)].join(" ").toLowerCase().includes(word));

let returnFocus;
function preview(item, trigger) {
  returnFocus = trigger;
  $("#title").textContent = item.name;
  $("#intro").textContent = "Move the 120 N load along a simply supported 2 m beam. Ignore its own weight." +
    (item.adapter === "konva" ? " Drag the marker or use the slider." : " Try the slider or arrow keys.");
  $("#details").textContent = item.kib+" KiB compressed JavaScript for this isolated preview. The public site loads none of this code.";
  const frame = document.createElement("iframe");
  frame.setAttribute("sandbox","allow-scripts");
  frame.title = item.name+" beam control";
  frame.src = item.adapter+".html";
  $("#example").replaceChildren(frame);
  modal.showModal();
}
modal.addEventListener("close",() => {
  $("#example").replaceChildren();
  returnFocus?.focus({preventScroll:true});
  returnFocus = null;
});

function filter() {
  const results = tools.filter(visible);
  if ($("#sort").value === "score") results.sort((a,b) => b.score-a.score);
  if ($("#sort").value === "group") results.sort((a,b) => a.group.localeCompare(b.group));
  $("#count").textContent = results.length+" of "+tools.length+" tools · Scores show fit for Aether out of 10.";
  const cards = results.map(item => {
    const card = $("template").content.firstElementChild.cloneNode(true);
    card.dataset.kind = item.verdict;
    const fill = (s,v) => { card.querySelector(s).textContent = v; };
    fill(".group",String(item.id).padStart(2,"0")+" / "+item.group);
    fill(".badge",item.verdict === "DEFER" ? "DEFER / ISOLATE" : item.verdict);
    fill("h2",item.name);
    fill(".meta",(item.id === 14 ? "Review only" : item.runtime)+" · "+(item.version || item.dependency)+" · "+item.score+"/10");
    fill(".role",item.role); fill(".description",item.boundary);
    const row = card.querySelector(".row");
    if (item.repo) {
      const link = document.createElement("a");
      link.textContent = "Source ↗"; link.href = "https://github.com/"+item.repo;
      link.target = "_blank"; link.rel = "noopener noreferrer"; link.setAttribute("aria-label",item.name+" source");
      row.append(link);
    }
    if (item.adapter) {
      const run = document.createElement("button");
      run.textContent = "Try preview"; run.className = "open";
      run.setAttribute("aria-label","Try "+item.name); run.dataset.engine = item.adapter;
      run.addEventListener("click",() => preview(item, run)); row.append(run);
    }
    return card;
  });
  $("#list").replaceChildren(...(cards.length ? cards : ["No matches. Try a different word or reset your filters."]));
}
$("#style").onclick = e => {
  const paper = document.documentElement.classList.toggle("paper");
  e.currentTarget.textContent = paper ? "Blue Hour" : "Sticker Book";
};
$("#clear").onclick = () => {
  for (const f of document.querySelectorAll("select,input")) f.value = f.id === "sort" ? "id" : "";
  only.setAttribute("aria-pressed","false"); only.textContent = "Previews only"; filter();
};
only.onclick = () => {
  const activate = only.getAttribute("aria-pressed") === "false";
  only.setAttribute("aria-pressed",String(activate)); only.textContent = activate ? "Show all tools" : "Previews only";
  filter();
};
$(".filters").addEventListener("input",filter);
filter();
addEventListener("message", event => {
  const frame = modal.querySelector("iframe");
  if (modal.open && frame && event.source === frame.contentWindow && event.data === "aether-preview-close") {
    modal.close();
  }
});
