(() => {
  const sheet = document.querySelector("#ink-sheet");
  const strokes = document.querySelector("#strokes");
  const tip = document.querySelector("#ink-tip");
  const count = document.querySelector("#stroke-count");
  const undo = document.querySelector("#undo-stroke");
  const slider = document.querySelector("#resistance");
  const motion = matchMedia("screen and (prefers-reduced-motion: no-preference)");
  let resistance = slider.valueAsNumber / 100;

  // Integrate a damped spring in small time steps, independent of display refresh rate.
  function advance(axis, target, elapsed) {
    const frequency = 25 - resistance * 8;
    const damping = 2 * frequency * (.72 + .45 * resistance);
    for (let remaining = Math.min(elapsed, .05); remaining > 0; remaining -= 1 / 120) {
      const dt = Math.min(remaining, 1 / 120);
      axis.speed += ((target - axis.position) * frequency * frequency - axis.speed * damping) * dt;
      axis.position += axis.speed * dt;
    }
  }

  slider.addEventListener("input", () => {
    resistance = slider.valueAsNumber / 100;
    const feel = resistance < .34 ? "Loose" : resistance > .66 ? "Firm" : "Balanced";
    document.querySelector("#feel").textContent = feel;
    slider.setAttribute("aria-valuetext", slider.value + " percent, " + feel.toLowerCase());
  });

  const rail = document.querySelector(".ink-rail");
  const track = rail.querySelector(".ink-track");
  const guide = rail.querySelector("#rail-guide");
  const trace = rail.querySelector(".rail-ink");
  const stylus = rail.querySelector(".scroll-stylus");
  let guideLength = 0;
  const travel = {position: 0, speed: 0};
  let railFrame = 0, railTime = 0, travelTarget = 0, trackWidth = 0, trackHeight = 0;

  function paintRail(time) {
    railFrame = 0;
    advance(travel, travelTarget, railTime ? (time - railTime) / 1000 : 1 / 60);
    const moving = Math.abs(travel.position - travelTarget) > .00012 || Math.abs(travel.speed) > .0008;
    if (!moving) { travel.position = travelTarget; travel.speed = 0; }
    const progress = Math.min(1, Math.max(0, travel.position));
    const point = guide.getPointAtLength(progress * guideLength);
    const angle = -23 + Math.max(-12, Math.min(12, travel.speed * 14));
    stylus.style.transform = 'translate(' + point.x / 1000 * trackWidth + 'px,' +
      (point.y / 20 * trackHeight - 3.5) + 'px) rotate(' + angle + 'deg)';
    trace.style.strokeDashoffset = 1 - progress;
    railTime = moving ? time : 0;
    if (moving) railFrame = requestAnimationFrame(paintRail);
  }

  function updateTarget() {
    if (rail.hidden || document.hidden) return;
    const range = document.documentElement.scrollHeight - document.documentElement.clientHeight;
    travelTarget = range > 0 ? Math.max(0, Math.min(1, window.scrollY / range)) : 0;
    if (!railFrame) railFrame = requestAnimationFrame(paintRail);
  }

  function measureRail() {
    guideLength = guide.getTotalLength();
    trackWidth = track.clientWidth;
    trackHeight = track.clientHeight;
    updateTarget();
  }

  const sizeObserver = window.ResizeObserver ? new ResizeObserver(measureRail) : null;
  function configureRail() {
    cancelAnimationFrame(railFrame);
    railFrame = railTime = 0;
    rail.hidden = !motion.matches || document.hidden;
    if (rail.hidden) {
      window.removeEventListener("scroll", updateTarget);
      window.removeEventListener("resize", measureRail);
      sizeObserver?.disconnect();
      return;
    }
    measureRail();
    travel.position = travelTarget;
    travel.speed = 0;
    window.addEventListener("scroll", updateTarget, {passive: true});
    window.addEventListener("resize", measureRail);
    sizeObserver?.observe(document.body);
  }

  let active = null, pointer = null, inkFrame = 0, inkTime = 0;
  function updateTools() {
    const n = strokes.childElementCount;
    count.textContent = n + (n === 1 ? " stroke" : " strokes");
    undo.disabled = n === 0;
  }

  function newPath() {
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("vector-effect", "non-scaling-stroke");
    path.setAttribute("stroke", "currentColor");
    path.setAttribute("stroke-width", "2.6");
    strokes.append(path);
    updateTools();
    return path;
  }

  function coordinates(event) {
    const rect = sheet.getBoundingClientRect();
    return { x: Math.max(0, Math.min(600, (event.clientX - rect.left) * 600 / rect.width)),
      y: Math.max(0, Math.min(240, (event.clientY - rect.top) * 240 / rect.height)) };
  }

  function drawPoint(x, y) {
    const point = x.toFixed(1) + " " + y.toFixed(1);
    if (point === active.lastPoint) return;
    active.lastPoint = point;
    active.geometry += " L" + point;
    active.path.setAttribute("d", active.geometry);
    tip.setAttribute("cx", x);
    tip.setAttribute("cy", y);
  }

  function endStroke() {
    cancelAnimationFrame(inkFrame);
    inkFrame = inkTime = 0;
    if (active) drawPoint(active.target.x, active.target.y);
    active = null;
    pointer = null;
    tip.setAttribute("visibility", "hidden");
  }

  function paintInk(time) {
    inkFrame = 0;
    if (!active) return;
    const {x, y, target} = active;
    const elapsed = inkTime ? (time - inkTime) / 1000 : 1 / 60;
    advance(x, target.x, elapsed);
    advance(y, target.y, elapsed);
    drawPoint(x.position, y.position);
    if (Math.hypot(target.x - x.position, target.y - y.position) < .24 && Math.hypot(x.speed,y.speed) < 2) {
      drawPoint(target.x, target.y);
      x.position = target.x; y.position = target.y; x.speed = y.speed = inkTime = 0;
      if (pointer === null) endStroke();
      return;
    }
    inkTime = time;
    inkFrame = requestAnimationFrame(paintInk);
  }

  function moveInk(event) {
    active.target = coordinates(event);
    if (!motion.matches || document.hidden) drawPoint(active.target.x, active.target.y);
    else if (!inkFrame) inkFrame = requestAnimationFrame(paintInk);
  }

  sheet.addEventListener("pointerdown", event => {
    if (!event.isPrimary || event.button !== 0 || pointer !== null) return;
    endStroke();
    const target = coordinates(event);
    const path = newPath();
    const geometry = "M" + target.x.toFixed(1) + " " + target.y.toFixed(1) + "l0.02 0";
    active = {path, geometry, target, x: {position: target.x, speed: 0}, y: {position: target.y, speed: 0}};
    drawPoint(target.x, target.y);
    pointer = event.pointerId;
    sheet.setPointerCapture(pointer);
    tip.setAttribute("visibility", "visible");
  });
  sheet.addEventListener("pointermove", event => {
    if (active && pointer === event.pointerId) moveInk(event);
  });
  sheet.addEventListener("pointerup", event => {
    if (!active || pointer !== event.pointerId) return;
    moveInk(event);
    pointer = null;
    if (!motion.matches || document.hidden) endStroke();
  });
  for (const name of ["pointercancel", "lostpointercapture"]) {
    sheet.addEventListener(name, event => { if (pointer === event.pointerId) endStroke(); });
  }

  document.querySelector("#try-stroke").addEventListener("click", () => {
    endStroke();
    const path = newPath();
    const y = 122 + (strokes.childElementCount % 4 - 1) * 12;
    path.setAttribute("d", "M72 " + y + " c55 0 65 -76 108 -76 s48 124 91 124 s65 -99 108 -99 s58 51 141 51");
    path.setAttribute("pathLength", "1");
    if (motion.matches && path.animate) {
      path.animate([{strokeDasharray:"1",strokeDashoffset:"1"},{strokeDasharray:"1",strokeDashoffset:"0"}],
        {duration: 550 + resistance * 500, easing:"ease-in-out"});
    }
  });
  undo.addEventListener("click", () => { endStroke(); strokes.lastElementChild?.remove(); updateTools(); });
  function preferencesChanged() {
    endStroke();
    if (!motion.matches || document.hidden) {
      for (const effect of strokes.getAnimations?.({subtree: true}) ?? []) effect.cancel();
    }
    configureRail();
  }
  motion.addEventListener("change", preferencesChanged);
  document.addEventListener("visibilitychange", preferencesChanged);
  window.addEventListener("pageshow", configureRail);
  sheet.classList.add("ink-ready");
  for (const control of document.querySelectorAll("[data-ink-controls]")) control.hidden = false;
  configureRail();
})();
