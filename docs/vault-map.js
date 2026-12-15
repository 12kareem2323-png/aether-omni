// Every dot opens an editable note. The demo derives solid lines from wiki
// links in the current text and dotted lines from shared words, all in memory.
(() => {
  "use strict";
  const map = document.querySelector("#map");
  const atlas = map.querySelector(".atlas");
  const stage = map.querySelector(".atlas-stage");
  const graph = map.querySelector(".atlas-nodes");
  const lines = map.querySelector(".atlas-links");
  const count = map.querySelector("#map-count");
  const select = map.querySelector("#map-find");
  const preview = map.querySelector("#map-preview");
  const related = map.querySelector(".atlas-neighbours");
  const pin = map.querySelector("#map-link");
  const status = map.querySelector("#map-status");
  const open = map.querySelector("#map-open");
  const extras = [
    ["inertia","Newton’s first law","Mechanics","When forces balance, acceleration is zero. A trolley at rest stays at rest. A moving trolley continues at constant velocity.", "force", "trolley"],
    ["trolley","Trolley test","Mechanics","A 6 N push on a 2 kg trolley produces an acceleration of 3 m/s². Keep the mass fixed for the next trial.","force","lab","friction"],
    ["friction","Rolling friction","Mechanics","The trolley slowed down once the pull stopped. A resisting force acts against the motion.","force","slope"],
    ["slope","Inclined plane","Mechanics","Measure the angle of the ramp. A steeper slope increases the component of weight acting down the ramp.","height","lab"],
    ["speed","Average speed","Mechanics","Divide the distance travelled by the elapsed time. A speed of 2 m/s means 2 m travelled each second, on average.","lab","trolley"],
    ["height","Energy transfer","Mechanics","As the trolley rolls downhill, gravitational potential energy decreases and kinetic energy increases.","force","swing"],
    ["swing","Pendulum energy","Mechanics","The bob moves fastest at the lowest point. Its kinetic energy is greatest there. Plot the speed against the elapsed time.","pendulum","lecture"],
    ["torque","Turning effect","Mechanics","The moment of a force is the force multiplied by its perpendicular distance from the pivot.","lecture","force"],
    ["accuracy","Uncertainty","Physics lab","Starting a stopwatch by hand introduces reaction time. Measure ten swings together to reduce the relative timing error.","pendulum","lab"],
    ["graph","Plot the results","Physics lab","Plot elapsed time along the horizontal axis and distance on the vertical axis. The gradient gives the speed.","lab","speed","study"],
    ["weather","Light readings","Field work","Record light levels in the morning and again at midday. Keep the sensor facing the same way.","journal","spectrum"],
    ["spectrum","Visible light","Field work","A prism spreads white light into a spectrum. Different wavelengths refract by different amounts.","study","journal"],
    ["pigment","Paint samples","Field work","A blue pigment absorbs some wavelengths and reflects others. Try mixing two paints in equal amounts.","study","spectrum"],
    ["observations","Sketchbook","Field work","Draw the field station in pencil. Add colour samples in the margin and label the light source.","journal","pigment"]
  ];
  for (const [key, title, topic, text] of extras) pages[key] = {title, topic, text};
  for (const [key,,,, ...targets] of extras) {
    pages[key].text += "\n\n" + targets.map(other => "[[" + pages[other].title + "]]").join(" · ");
  }
  const anchors = {
    inertia:[12,26], torque:[24,14], lecture:[40,22], force:[30,41], trolley:[41,56], friction:[13,38],
    slope:[12,61], height:[25,76], swing:[40,84], speed:[27,57],
    pendulum:[60,16], accuracy:[76,19], lab:[65,38], graph:[58,59], weather:[89,38],
    journal:[79,51], spectrum:[89,64], study:[71,70], pigment:[79,84], observations:[59,84],
  };
  const colours = {Mechanics:"#beacff","Physics lab":"#66e7e1","Field work":"#ffbc7b"};
  const folder = key => pages[key].personal ? "My notes" : pages[key].topic ||
    ({lecture:"Mechanics", pendulum:"Physics lab"})[key] || "Field work";
  const name = key => displayTitle(pages[key]);
  const normalize = value => value.trim().normalize("NFC").toLowerCase();
  const stop = new Set("and are because could every first from have just keep more most note page same some than that their then they this time into were what while will with would your".split(" "));
  const pair = (a, b) => a < b ? a + ":" + b : b + ":" + a;
  const clamp = (x, low, high) => Math.min(high, Math.max(low, x));
  const svg = "http://www.w3.org/2000/svg";
  const coords = new Map();
  const overrides = {brain:new Map(), network:new Map()};
  let layout = "brain", depth = 0, focus = "force", data, shown, dragging, insertion;
  let visible = false, frame = 0, dirty = true, timer, sequence = 0;
  function readMap() {
    const records = new Map(), titles = new Map(), links = new Map();
    const keys = Object.keys(pages);
    for (const key of keys) {
      const title = normalize(name(key));
      titles.set(title, titles.has(title) ? null : key); // ambiguous names do not resolve
    }
    // Keep a bounded, recent view on huge browser libraries. The dropdown can
    // pull any older note into view. Don't scan sketches or attachment bytes.
    const active = new Set([focus, currentPage, ...Object.keys(anchors),
      ...keys.filter(k => pages[k].personal).sort((a,b) => pages[b].created - pages[a].created).slice(0, 60)]);
    for (const key of active) {
      if (!pages[key]) continue;
      const text = notebookTextParts(key).map(p => p.slice(0, 12000)).join("\n").slice(0, 25000);
      const prose = text.replace(/```[\s\S]*?(?:```|$)|`[^`\n]*`/g, " ");
      const refs = [...prose.matchAll(/\[\[([^\]|\n#]+)(?:[|#][^\]\n]*)?\]\]/g)].map(m => normalize(m[1]));
      const body = prose.replace(/\[\[[^\]\n]*\]\]/g, " ");
      const tokens = normalize(name(key) + " " + body).match(/[\p{L}\p{N}]{4,}/gu) || [];
      const terms = new Set(tokens.filter(t => !stop.has(t)).slice(0, 120));
      records.set(key, {key, refs, terms, text, neighbours:new Set()});
    }
    function add(a, b, reason) {
      if (a === b || !records.has(b) || links.has(pair(a,b))) return;
      links.set(pair(a,b), {a, b, reason});
      records.get(a).neighbours.add(b);
      records.get(b).neighbours.add(a);
    }
    for (const item of records.values()) {
      for (const title of item.refs) add(item.key, titles.get(title), "");
    }
    // Propose at most two new neighbours per page. Explicit links always win.
    for (const a of records.values()) {
      const matches = [];
      for (const b of records.values()) {
        if (a === b || links.has(pair(a.key,b.key))) continue;
        const shared = [...a.terms].filter(word => b.terms.has(word));
        if (shared.length >= 2) matches.push({key:b.key, shared});
      }
      matches.sort((a,b) => b.shared.length - a.shared.length);
      for (const match of matches.slice(0,2)) add(a.key, match.key, match.shared.slice(0,2).join(", "));
    }
    return {records, titles, links};
  }
  function activeKeys() {
    if (!depth) return new Set(data.records.keys());
    const keys = new Set([focus]);
    for (let i=0; i<depth; i++) {
      for (const key of [...keys]) for (const other of data.records.get(key).neighbours) keys.add(other);
    }
    return keys;
  }
  // Seed a deterministic spring layout. Work in normalised coordinates to
  // keep node positions through a resize. There is no idle simulation.
  function targets() {
    const all = [...data.records.values()];
    const result = new Map();
    all.forEach(({key}, i) => {
      const angle = (i+1) * 2.39996, r = Math.sqrt((i+1)/all.length);
      const [x,y] = anchors[key] || [50 + 36*r*Math.sin(angle), 50 + 39*r*Math.cos(angle)];
      result.set(key, {x,y});
    });
    if (layout === "network") {
      const points = [...result.values()];
      for (let step=0; step<90; step++) {
        for (let i=0; i<points.length; i++) {
          const a = points[i];
          for (let j=i+1; j<points.length; j++) {
            const b = points[j], x = a.x-b.x, y = a.y-b.y;
            const push = 10 / Math.max(12, x*x+y*y);
            a.x+=x*push; a.y+=y*push; b.x-=x*push; b.y-=y*push;
          }
        }
        for (const edge of data.links.values()) {
          const a = result.get(edge.a), b = result.get(edge.b);
          const pull = edge.reason ? 0.009 : 0.031;
          const x = (a.x-b.x)*pull, y = (a.y-b.y)*pull;
          a.x-=x; a.y-=y; b.x+=x; b.y+=y;
        }
        for (const p of points) {
          p.x=clamp(p.x+(50-p.x)*.008, 7,93);
          p.y=clamp(p.y+(50-p.y)*.008, 7,91);
        }
      }
    }
    for (const [key,at] of overrides[layout]) if (result.has(key)) result.set(key,{...at});
    return result;
  }
  function draw() {
    for (const key of shown) {
      const p = coords.get(key);
      data.records.get(key).button.style.transform =
        "translate3d(" + p.x * stageWidth / 100 + "px," + p.y * stageHeight / 100 + "px,0) translate(-50%,-50%)";
    }
    for (const {a,b,line} of data.links.values()) {
      if (!line) continue;
      const from = coords.get(a), to = coords.get(b);
      line.setAttribute("x1", from.x + "%"); line.setAttribute("y1", from.y + "%");
      line.setAttribute("x2", to.x + "%"); line.setAttribute("y2", to.y + "%");
    }
  }
  let stageWidth = 1, stageHeight = 1;
  function measure() {
    stageWidth = stage.clientWidth;
    stageHeight = stage.clientHeight;
    if (!shown) return;
    draw();
    labelVisible();
  }
  function labelVisible() {
    // Resizing or leaving the expanded editor can happen between a page
    // change and its debounced graph rebuild. Never mix those two snapshots.
    if (dirty || !shown?.has(focus) || !data?.records.has(focus)) return;
    const bounds = [];
    const ordered = [focus, ...data.records.get(focus).neighbours, ...shown];
    const compact = stageWidth < 490;
    for (const key of new Set(ordered)) {
      if (!shown.has(key)) continue;
      const item = data.records.get(key), p = coords.get(key);
      const x = p.x * stageWidth/100, y = p.y * stageHeight/100;
      const width = Math.min(132, name(key).length * 6.2 + 18);
      const dx = clamp(x, width/2, stageWidth-width/2) - x;
      const above = y > stageHeight - 38;
      const rect = [x - width/2 + dx, y + (above?-35:12), x + width/2 + dx, y + (above?-12:35)];
      const conflict = bounds.some(([l,t,r,b]) => l < rect[2] && r > rect[0] && t < rect[3] && b > rect[1]);
      const show = key === focus || (!conflict && (!compact || bounds.length < 4) && bounds.length < 24);
      item.label.hidden = !show;
      item.label.style.setProperty("--offset", dx + "px");
      item.label.classList.toggle("above", above);
      if (show) bounds.push(rect);
    }
  }
  function move() {
    cancelAnimationFrame(frame);
    const end = targets(), start = new Map(coords);
    // Selecting a node changes its neighbours, not the layout. Avoid fading
    // all labels and scheduling an identical frame for every dot on a click.
    const stationary = [...shown].every(k => start.has(k) &&
      Math.abs(start.get(k).x - end.get(k).x) + Math.abs(start.get(k).y - end.get(k).y) < .01);
    if (stationary) {
      frame = 0;
      draw();
      labelVisible();
      return;
    }
    for (const k of shown) if (!start.has(k)) start.set(k, {x:50, y:50});
    const startTime = performance.now();
    const id = ++sequence;
    function paint(now) {
      if (id !== sequence) return;
      const t = motionSetting.matches || !visible ? 1 : clamp((now-startTime)/600,0,1);
      const s = t===1 ? 1 : 1 - Math.exp(-6*t)*Math.cos(6*t);
      for (const key of shown) {
        const a=start.get(key), b=end.get(key);
        coords.set(key,{x:a.x+(b.x-a.x)*s, y:a.y+(b.y-a.y)*s});
      }
      draw();
      if (t<1) frame=requestAnimationFrame(paint);
      else { frame=0; labelVisible(); }
    }
    paint(startTime);
  }
  function selectNote(key) {
    if (!pages[key]) return;
    const wasKeyboard = graph.contains(document.activeElement);
    focus = key;
    insertion = null;
    if (!data?.records.has(key)) dirty = true;
    render();
    if (wasKeyboard) data.records.get(key).button.focus({preventScroll:true});
  }
  function render() {
    clearTimeout(timer);
    if (!pages[focus]) focus=currentPage;
    if (dirty) {
      data=readMap();
      select.replaceChildren(...Object.keys(pages).sort((a,b) =>
        name(a).localeCompare(name(b))).map(key => new Option(name(key),key)));
      dirty=false;
    }
    select.value=focus;
    shown=activeKeys();
    atlas.dataset.layout=layout;
    for (const b of atlas.querySelectorAll("[data-hops]")) b.setAttribute("aria-pressed",String(+b.dataset.hops===depth));
    for (const b of atlas.querySelectorAll("button[data-layout]")) b.setAttribute("aria-pressed",String(b.dataset.layout===layout));
    let n=0;
    lines.replaceChildren();
    for (const edge of data.links.values()) {
      edge.line = null;
      if (!shown.has(edge.a) || !shown.has(edge.b)) continue;
      n++;
      const line = document.createElementNS(svg,"line");
      if (edge.reason) line.classList.add("match");
      if (edge.a===focus || edge.b===focus) line.classList.add("direct");
      edge.line = line;
      lines.append(line);
    }
    graph.replaceChildren();
    for (const key of shown) {
      const item = data.records.get(key);
      const dot = document.createElement("button");
      dot.type = "button";
      dot.dataset.key = key;
      dot.className = "atlas-dot";
      dot.setAttribute("aria-pressed", String(key===focus));
      dot.setAttribute("aria-label","Preview " + name(key));
      dot.title=name(key);
      dot.style.setProperty("--hue",colours[folder(key)] || "#ff99bf");
      dot.style.setProperty("--size",Math.min(17,8+item.neighbours.size*1.1)+"px");
      dot.classList.toggle("near",data.records.get(focus).neighbours.has(key));
      const label=document.createElement("span");
      label.textContent=name(key);
      label.hidden=true;
      dot.append(label);
      item.button=dot;
      item.label=label;
      graph.append(dot);
    }
    move();
    count.textContent=shown.size+" of "+Object.keys(pages).length+" notes · "+n+" connections";
    showPreview();
  }
  function showPreview() {
    const record=data.records.get(focus);
    preview.querySelector(".atlas-topic").textContent=folder(focus);
    preview.querySelector("h3").textContent=[pages[focus].emoji,name(focus)].filter(Boolean).join(" ");
    preview.querySelector(".atlas-quote").textContent=record.text.split("\n").find(row=>row.trim()) || "No text yet";
    if (!motionSetting.matches && visible) preview.animate?.([{opacity:.35,transform:"translateY(6px)"},{opacity:1,transform:"none"}],{duration:235});
    open.setAttribute("aria-label","Open note " + name(focus));
    const isCurrent = focus===currentPage;
    const undo = insertion?.from===currentPage && insertion.to===focus && insertion.field.value===insertion.after;
    const linked = data.links.get(pair(focus,currentPage))?.reason==="";
    pin.hidden = isCurrent;
    pin.disabled = !undo && (linked || /[\[\]|#\n]/.test(name(focus)) || data.titles.get(normalize(name(focus)))!==focus);
    pin.textContent=undo ? "Undo link" : linked ? "Already linked" : "Link from current note";
    status.textContent=isCurrent ? "Open in the editor" : pin.disabled && !linked ?
      "Choose a unique, simple note title to link." : "Current note · " + name(currentPage);
    related.replaceChildren();
    for (const key of record.neighbours) {
      const other = document.createElement("button"), reason=data.links.get(pair(key,focus)).reason;
      other.type="button";
      other.textContent="↗  " + name(key);
      other.title = reason ? "Shared words · "+reason : "Linked in these notes";
      other.addEventListener("click",()=>selectNote(key));
      related.append(other);
    }
  }
  function visit() {
    switchPage(focus);
    notebook.scrollIntoView({block:"center",behavior:motionSetting.matches?"instant":"smooth"});
    editor.focus({preventScroll:true});
  }
  open.addEventListener("click",visit);
  pin.addEventListener("click",()=>{
    if (pin.disabled || pin.hidden || !pages[focus]) return;
    const field = blocks.lastElementChild;
    if (insertion?.from===currentPage && insertion.to===focus && insertion.field===field && insertion.after===field.value) {
      field.value=insertion.before;
      insertion=null;
    } else {
      const before=field.value;
      const after=before+(before.trim()?"\n\n":"")+"[["+name(focus)+"]]";
      field.value=after;
      insertion={from:currentPage,to:focus,field,before,after};
    }
    field.dispatchEvent(new Event("input",{bubbles:true}));
    clearTimeout(timer);
    dirty=true;
    render();
  });
  select.addEventListener("change",()=>selectNote(select.value));
  for (const control of atlas.querySelectorAll("button[data-layout]")) control.addEventListener("click",()=>{
    layout=control.dataset.layout; render();
  });
  for (const control of atlas.querySelectorAll("[data-hops]")) control.addEventListener("click",()=>{
    depth=Number(control.dataset.hops); render();
  });
  atlas.querySelector(".atlas-reset").addEventListener("click",()=>{ overrides[layout].clear();render(); });
  graph.addEventListener("click",event=>{
    const button=event.target.closest("button");
    if (button && !button.dragged) selectNote(button.dataset.key);
    if (button) button.dragged=false;
  });
  graph.addEventListener("pointerdown",event=>{
    const button=event.target.closest("button");
    if (!button || event.button || !event.isPrimary) return;
    button.dragged=false;
    const point=coords.get(button.dataset.key);
    if (!point || dirty) return;
    dragging={button,id:event.pointerId,point,startX:event.clientX,startY:event.clientY};
    button.setPointerCapture(event.pointerId);
  });
  graph.addEventListener("pointermove",event=>{
    if (!dragging || dragging.id!==event.pointerId) return;
    const {button,point,startX,startY}=dragging;
    const dx=event.clientX-startX,dy=event.clientY-startY;
    if (!button.dragged && Math.hypot(dx,dy)<4) return;
    cancelAnimationFrame(frame);
    const position={x:clamp(point.x+100*dx/stageWidth,4,96),y:clamp(point.y+100*dy/stageHeight,6,92)};
    button.dragged=true;
    overrides[layout].set(button.dataset.key,position);
    coords.set(button.dataset.key,position);
    draw();
  });
  function release() {
    if (dragging?.button.dragged) {
      // Finish any other nodes whose animation was interrupted by a drag.
      move();
      labelVisible();
    }
    dragging=null;
  }
  graph.addEventListener("lostpointercapture",release);
  graph.addEventListener("pointercancel",release);
  function changed() {
    dirty=true;
    clearTimeout(timer);
    if (!visible) return;
    timer=setTimeout(render,200);
  }
  notebook.addEventListener("pagechange",()=>{focus=currentPage; insertion=null;changed();});
  notebook.addEventListener("librarychange",changed);
  titleInput.addEventListener("input",changed);
  blocks.addEventListener("input",changed);
  reset.addEventListener("click",changed);
  notebook.querySelector("[data-open-map]").addEventListener("click",()=>{
    if (notebookWindow.open) {
      notebookWindow.dataset.followMap = "yes";
      notebookWindow.close();
    }
    focus=currentPage;
    dirty=true;
    render();
    map.scrollIntoView({block:"start",behavior:motionSetting.matches?"instant":"smooth"});
    select.focus({preventScroll:true});
  });
  function show(active) {
    visible=active;
    if (active && dirty) render();
  }
  if ("IntersectionObserver" in window) {
    new IntersectionObserver(entries=>show(entries.at(-1).isIntersecting),{rootMargin:"120px 0px"}).observe(atlas);
  } else show(true);
  if ("ResizeObserver" in window) new ResizeObserver(measure).observe(stage);
  else window.addEventListener("resize",measure);
  measure();
})();
