// Optional motion only. A failed chunk must leave a working notebook, links,
// manual slider, persistent appearance and the numerical answer intact.
(() => {
  "use strict";
  const root = document.documentElement;
  const byID = id => document.getElementById(id);
  const button = byID("studio-toggle");
  const mast = document.querySelector(".mast");
  const hero = document.querySelector(".lookout");
  const chunks = window.AetherMotion = Object.create(null);
  const requests = new Map();
  function load(name) {
    if (requests.has(name)) return requests.get(name);
    const pending = new Promise(resolve => {
      const script = document.createElement("script");
      script.src = "assets/motion/" + name + ".js?v=41";
      script.onload = script.onerror = () => {
        if (!chunks[name]) requests.delete(name);
        resolve(chunks[name]);
        script.remove();
      };
      document.head.append(script);
    });
    requests.set(name,pending);
    return pending;
  }

  // Only respond to direct actions. No global hover work, and no event
  // listener intercepts the writing surfaces, including ink and selection.
  const waveTargets = ".hero-download, #studio-toggle, #keep-beam, #beam-gif, .tile-set button, #add-board, .beam-steps button";
  document.querySelectorAll(waveTargets).forEach(node => {
    const ink = event => {
      if (!deskMotion.allow.matches || node.disabled || (!event.isPrimary && event.type === "pointerdown") ||
          (event.type === "pointerdown" && event.button !== 0) || (event.type === "click" && event.detail)) return;
      const rect = node.getBoundingClientRect();
      const span = Math.hypot(rect.width,rect.height);
      if (!span) return;
      const keyboard = event.type === "click";
      const x = keyboard ? rect.width/2 : event.clientX-rect.left;
      const y = keyboard ? rect.height/2 : event.clientY-rect.top;
      const previous = node.querySelector(".tactile-wave i");
      if (previous) deskMotion.finish(previous);
      const clip = document.createElement("i"), wave = document.createElement("i");
      clip.className = "tactile-wave";
      clip.setAttribute("aria-hidden","true");
      Object.assign(wave.style, {width:span*2+"px",height:span*2+"px",left:x-span+"px",top:y-span+"px"});
      clip.append(wave);
      node.append(clip);
      deskMotion.play(wave,[{transform:"scale(.04)",opacity:.17},{transform:"scale(1)",opacity:0}],
        deskMotion.timing.durations.confirm,() => clip.remove());
    };
    node.addEventListener("pointerdown",ink,{passive:true});
    node.addEventListener("click",ink);
  });

  function showLabel() {
    const dark = root.dataset.studio === "blue";
    const target = dark ? "Sticker Book" : "Blue Hour";
    document.querySelector('meta[name="theme-color"]').content = dark ? "#171721" : "#dceeff";
    button.title = "Switch to " + target;
    button.setAttribute("aria-label",button.title);
    button.querySelector("span").textContent = target;
    button.querySelector("use").setAttribute("href",dark ? "#sym-sun" : "#sym-moon");
    button.hidden = false;
  }
  let sequence = 0;
  async function entrance() {
    const ticket = ++sequence;
    if (!deskMotion.allow.matches || !hero.getClientRects().length || hero.getBoundingClientRect().bottom < 0) return;
    const controls = await load("surface");
    if (controls && ticket === sequence && deskMotion.allow.matches && scrollY < 72) {
      controls.reveal([...hero.querySelectorAll(".alpine-title > span > span,.paper-title,.lead,.actions")],deskMotion.timing.distance.reach);
    }
  }
  button.addEventListener("click", () => {
    // Preserve the current reading position even if the alternate typography
    // changes the height of everything above it. Do not replace a single node.
    const anchor = [...document.querySelectorAll("#notebook,main>section:not(.hero),footer")]
      .find(node => node.getBoundingClientRect().bottom > mast.offsetHeight);
    const before = anchor?.getBoundingClientRect().top;
    const preserve = before != null && before < innerHeight * .56 && scrollY > 80;
    root.dataset.studio = root.dataset.studio === "blue" ? "sticker" : "blue";
    try { localStorage.setItem("aether-studio-v1", root.dataset.studio); } catch { /* in-memory only */ }
    showLabel();
    document.dispatchEvent(new CustomEvent("aetherstudio", {detail:root.dataset.studio}));
    if (preserve) scrollBy({top:anchor.getBoundingClientRect().top - before, behavior:"instant"});
    entrance();
  });
  showLabel();
  entrance();

  // Track the section a reader is looking at. No scroll listener or per-frame
  // geometry work. A narrow band avoids selecting the next section too early.
  if ("IntersectionObserver" in window) {
    const links = new Map([...mast.querySelectorAll("#nav-links a[href^='#']")]
      .map(link => [document.getElementById(link.hash.slice(1)), link]).filter(([target]) => target));
    const visible = new Set();
    let current, observer, ticket;
    function watch() {
      observer?.disconnect();
      visible.clear();
      const height = document.documentElement.clientHeight;
      const start = Math.min(height - 1, Math.max(88, Math.floor(height * .34)));
      observer = new IntersectionObserver(entries => {
        for (const entry of entries) {
          if (entry.isIntersecting) visible.add(entry.target);
          else visible.delete(entry.target);
        }
        const active = links.get([...visible].pop());
        if (active === current) return;
        current?.removeAttribute("aria-current");
        current = active;
        current?.setAttribute("aria-current","location");
      }, {rootMargin: "-" + start + "px 0px -" + Math.max(0,height-start-3) + "px 0px"});
      for (const target of links.keys()) observer.observe(target);
    }
    watch();
    window.addEventListener("resize", () => {
      clearTimeout(ticket);
      ticket = setTimeout(watch, deskMotion.timing.durations.page);
    },{passive:true});
  }
  function dock() { mast.classList.toggle("docked",scrollY > 20); }
  dock();
  if ("IntersectionObserver" in window) {
    const sentinel = document.createElement("div");
    sentinel.className = "mast-marker";
    sentinel.setAttribute("aria-hidden","true");
    hero.prepend(sentinel);
    new IntersectionObserver(dock).observe(sentinel);
  } else {
    addEventListener("scroll",dock,{passive:true});
  }

  const beam = byID("beam"), input = byID("load-distance"), readout = byID("beam-readout");
  const play = byID("balance-play"), reset = byID("balance-reset"), create = byID("keep-beam");
  const gif = byID("beam-gif"), status = byID("balance-status");
  let active, job = 0, tick = 10;
  const left = byID("left-force"), right = byID("right-force");
  const bars = [byID("beam-left"),byID("beam-right")];
  let dragging = false;
  function paint(value) {
    const change = value - tick;
    const item = beamStudy.result(value);
    tick = value;
    if (input.valueAsNumber !== tick) input.value = tick;
    deskMotion.roll(readout, item.distance + " m", change, dragging);
    input.setAttribute("aria-valuetext",item.distance+" metres. Left support "+item.left+
      " newtons. Right support "+item.right+" newtons.");
    deskMotion.roll(left, item.left + " N", -change, dragging);
    deskMotion.roll(right, item.right + " N", change, dragging);
    // These bars are the two shares of the same 120 N. Update both on
    // the same frame as the equation, including during a fast reversal.
    bars[0].style.transform = "scaleX(" + item.left/120 + ")";
    bars[1].style.transform = "scaleX(" + item.right/120 + ")";
    byID("beam-working").textContent = "Taking moments about the left support gives 120 N × " +
      item.distance + " m = " + item.moment + " N·m. The right support carries " + item.moment +
      " N·m ÷ 2 m = " + item.right + " N. The left carries 120 N − " + item.right + " N = " + item.left + " N.";
    byID("beam-arrow").setAttribute("transform","translate(" + (40+20*tick) + " 0)");
  }
  function stop() {
    job++;
    active?.();
    active = null;
    play.textContent = "Play";
    play.setAttribute("aria-pressed","false");
    play.hidden = !deskMotion.allow.matches;
    readout.removeAttribute("aria-hidden");
  }
  input.addEventListener("input",() => { stop(); paint(input.valueAsNumber); });
  input.addEventListener("pointerdown",() => {
    dragging = true;
    stop();
    for (const field of [readout,left,right]) deskMotion.finish(field);
  });
  for (const event of ["pointerup","pointercancel","blur"]) {
    window.addEventListener(event,() => { dragging = false; },{passive:true});
  }
  input.addEventListener("keydown",() => { dragging = false; });
  reset.addEventListener("click",() => { stop(); paint(10); });
  const lesson = byID("beam-lesson");
  const film = lesson.querySelector("video");
  film.addEventListener("play", stop);
  lesson.addEventListener("toggle", () => { if (!lesson.open) film.pause(); });
  play.addEventListener("click",async () => {
    film.pause();
    if (play.getAttribute("aria-pressed") === "true") return stop();
    const id = ++job;
    play.textContent = "Pause";
    play.setAttribute("aria-pressed","true");
    const demo = await load("beam");
    if (id !== job || !deskMotion.allow.matches) return;
    if (!demo) {
      stop();
      status.textContent = "Playback unavailable. Drag the slider or use the arrow keys.";
      return;
    }
    // No burst of live-region messages during playback. The range exposes
    // the current numbers whenever the user interacts with it.
    readout.setAttribute("aria-hidden","true");
    active = demo(tick, n => { if (id === job && n !== tick) paint(n); }, () => {
      active = null; stop();
    });
  });
  if ("IntersectionObserver" in window) {
    new IntersectionObserver(entries => {
      if (!entries[0].isIntersecting) { stop(); film.pause(); }
    }).observe(beam);
  }
  document.addEventListener("visibilitychange", () => { if (document.hidden) { stop(); film.pause(); } });
  deskMotion.allow.addEventListener("change",stop);
  beam.hidden = false;
  for (const link of document.querySelectorAll(".visit-beam")) link.hidden = false;
  paint(10); stop();
  create.addEventListener("click",() => {
    stop();
    film.pause();
    const value = beamStudy.result(tick);
    createNote("Balancing a beam · " + value.distance + " m",beamStudy.note(value));
    if (location.hash !== "#notebook") history.pushState(null,"","#notebook");
    const canvas = blocks.querySelector(".board-surface");
    const target = canvas || editor;
    target.focus({preventScroll:true});
    target.scrollIntoView({block:"center",behavior:deskMotion.reduce.matches ? "instant" : "smooth"});
  });

  // Encoding and its buffers live only in a short-lived worker. Do not
  // request the encoder or the success asset while the student is writing.
  const progress = byID("beam-export");
  const meter = progress.querySelector(".studio-meter");
  const percent = progress.querySelector("span");
  const cancelExport = byID("beam-cancel");
  let worker, timer, release, clearMark, localURL;
  function exported(n) {
    meter.setAttribute("aria-valuenow",String(n));
    percent.textContent = n + "%";
    meter.firstElementChild.style.transform = "scaleX("+n/100+")";
  }
  const supported = !!(window.Worker && window.OffscreenCanvas && /^https?:$/.test(location.protocol));
  gif.hidden = !supported;
  function dispose() {
    clearTimeout(timer);
    worker?.terminate();
    worker = null;
    gif.disabled = false;
    gif.textContent = "Save animation";
    if (document.activeElement === cancelExport) gif.focus({preventScroll:true});
    progress.hidden = true;
  }
  function hideMark() {
    clearTimeout(clearMark);
    release?.(); release = null;
    status.querySelector(".motion-ack")?.remove();
  }
  function cleanup() {
    dispose(); hideMark();
    if (localURL) URL.revokeObjectURL(localURL);
    localURL = null;
    status.replaceChildren();
  }
  cancelExport.addEventListener("click",() => {
    if (!worker) return;
    cleanup();
    status.textContent = "Animation cancelled.";
    gif.focus({preventScroll:true});
  });
  function fail() {
    dispose();
    status.textContent = "Couldn’t create a GIF here. You can still keep the diagram in a note.";
  }
  deskMotion.allow.addEventListener("change",hideMark);
  addEventListener("pagehide", () => { cleanup(); stop(); });
  gif.addEventListener("click",() => {
    if (worker || !supported) return;
    stop(); cleanup();
    gif.disabled = true;
    gif.textContent = "Preparing…";
    exported(0);
    progress.hidden = false;
    status.textContent = "Creating the animation on this device.";
    try {
      const run = worker = new Worker("assets/motion/encode-worker.js?v=41");
      timer = setTimeout(fail,18000);
      run.onerror = run.onmessageerror = () => { if (worker === run) fail(); };
      run.onmessage = async ({data}) => {
        if (worker !== run) return;
        if (Number.isInteger(data.progress) && data.progress >= 0 && data.progress <= 100) {
          exported(data.progress);
          return;
        }
        if (data.error || !data.bytes?.byteLength) return fail();
        dispose();
        const file = new Blob([data.bytes],{type:"image/gif"});
        const link = document.createElement("a");
        localURL = link.href = URL.createObjectURL(file);
        link.download = "Aether - Balancing a beam.gif";
        link.textContent = "Download GIF";
        status.replaceChildren("Ready. ", link);
        link.click();
        if (!deskMotion.allow.matches) return;
        const confirm = await load("confirm");
        if (confirm && deskMotion.allow.matches && link.isConnected) {
          const slot = document.createElement("span");
          slot.className = "motion-ack";
          slot.setAttribute("aria-hidden","true");
          status.prepend(slot);
          release = confirm(slot);
          clearMark = setTimeout(hideMark,1250);
        }
      };
      run.postMessage({tick});
    } catch { fail(); }
  });
})();
