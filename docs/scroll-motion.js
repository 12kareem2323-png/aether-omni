(() => {
  const motion = deskMotion.allow;
  const compact = matchMedia("(max-width: 600px), (max-height: 500px)");
  const hero = document.querySelector(".hero");
  const launch = document.querySelector(".demo-launch");
  const story = document.querySelector(".file-story");
  const stage = document.querySelector(".file-stage");
  const reveals = document.querySelectorAll(
    ".reveal, .section-intro, .explorer, .feature-grid article, .roadmap-list article, .faq-grid, .download-grid, .inside article, .theme-bar, .ink-copy"
  );
  if (!hero || !stage || !story || !window.IntersectionObserver) return;

  const visible = new Set();
  const played = new WeakSet();
  const animations = new Map();
  let frame = 0;
  const clamp = n => Math.max(0, Math.min(1, n));
  const ease = n => n * n * (3 - 2 * n);

  function paint() {
    frame = 0;
    const heroBox = visible.has(hero) ? hero.getBoundingClientRect() : null;
    const storyBox = visible.has(story) ? (compact.matches ? stage : story).getBoundingClientRect() : null;
    const height = document.documentElement.clientHeight;
    if (heroBox) {
      hero.style.setProperty("--hero-travel", clamp(-heroBox.top / heroBox.height).toFixed(4));
    }
    if (storyBox) {
      // On phones the illustration is above the text. Finish its whole sequence
      // while the illustration itself is still visible.
      const distance = compact.matches ? Math.max(140, height * .48) : storyBox.height * .70;
      const start = height * (compact.matches ? .73 : .58);
      const progress = clamp((start - storyBox.top) / distance);
      stage.style.setProperty("--source-lift", ease(clamp((progress - .05) / .36)).toFixed(4));
      stage.style.setProperty("--excerpt-lift", ease(clamp((progress - .55) / .37)).toFixed(4));
    }
  }
  function requestPaint() {
    if (!frame && visible.size) frame = requestAnimationFrame(paint);
  }

  const scenes = new IntersectionObserver(entries => {
    if (!motion.matches) return;
    for (const entry of entries) {
      if (entry.isIntersecting) visible.add(entry.target);
      else visible.delete(entry.target);
    }
    if (visible.size) {
      window.addEventListener("scroll", requestPaint, {passive: true});
      requestPaint();
    } else {
      window.removeEventListener("scroll", requestPaint);
    }
  }, {rootMargin: "80px 0px"});

  const control = "a[href], button, input, select, textarea, label, summary, [tabindex], [contenteditable], [role=button], [role=link]";
  const entrances = new IntersectionObserver(entries => {
    if (!motion.matches) return;
    const rows = new Map();
    for (const {target, isIntersecting, boundingClientRect: rect} of entries) {
      if (!isIntersecting || played.has(target)) continue;
      played.add(target);
      entrances.unobserve(target);
      if (!target.animate || target.matches(":focus-within, :target")) continue;
      const row = Math.round(rect.top / 4);
      const delay = 150 * Math.min(3, rows.get(row) || 0);
      rows.set(row, (rows.get(row) || 0) + 1);
      // Focus can cancel this animation between pointerdown and pointerup.
      // Never move a hit target or any of its parents during the reveal.
      const interactive = target.matches(control) || target.querySelector(control);
      const animation = interactive
        ? target.animate([{opacity: .82}, {opacity: 1}], {
            duration: deskMotion.timing.durations.settle, easing: "ease-out"
          })
        : target.animate(
            [{opacity: 0, transform: "translate3d(0,40px,0)"}, {opacity: 1, transform: "translate3d(0,0,0)"}],
            {duration: 600, delay, fill:"backwards", easing: "cubic-bezier(.18,.8,.24,1)"}
          );
      animations.set(target, animation);
      animation.onfinish = animation.oncancel = () => animations.delete(target);
    }
  }, {rootMargin: "0px 0px -5% 0px"});

  function revealFocusedContent(event) {
    for (const [target, animation] of animations) {
      if (target.contains(event.target)) animation.cancel();
    }
  }

  // Move only the label inside a stationary hit target. Cache its bounds
  // until scroll / resize and coalesce high-rate pointer samples.
  let magnetFrame = 0, bounds = null, pointX = 0, pointY = 0;
  const magnet = matchMedia("(any-hover:hover) and (any-pointer:fine)");
  function renderMagnet() {
    magnetFrame = 0;
    const rect = bounds ||= launch.getBoundingClientRect();
    if (!rect.width || !motion.matches || document.hidden) return;
    const radius = deskMotion.timing.distance.magnet;
    const dx = (clamp((pointX-rect.left)/rect.width)*2-1) * radius;
    const dy = (clamp((pointY-rect.top)/rect.height)*2-1) * radius;
    launch.style.setProperty("--pull-x", dx.toFixed(2)+"px");
    launch.style.setProperty("--pull-y", dy.toFixed(2)+"px");
  }
  function pullLaunch(event) {
    if (!magnet.matches || event.pointerType !== "mouse" || event.buttons) return;
    pointX = event.clientX;
    pointY = event.clientY;
    if (!magnetFrame) magnetFrame = requestAnimationFrame(renderMagnet);
  }
  function resetLaunch() {
    cancelAnimationFrame(magnetFrame);
    magnetFrame = 0;
    bounds = null;
    launch.style.removeProperty("--pull-x");
    launch.style.removeProperty("--pull-y");
  }
  for (const evt of ["blur","resize","scroll"]) addEventListener(evt, () => {
    if (bounds || magnetFrame) resetLaunch();
  }, {passive:true});
  launch.addEventListener("pointercancel",resetLaunch);
  document.addEventListener("aetherstudio",resetLaunch);

  // Smoothed pointer response on a decorative layer. Never transform the
  // text editor or a pointer hit target while the student is typing.
  const sky = hero.querySelector(".starfield");
  let parallax = 0, x = 0, y = 0, tx = 0, ty = 0, lastFrame = 0;
  function follow(time) {
    parallax = 0;
    if (!visible.has(hero) || !motion.matches || document.hidden) return;
    const step = lastFrame ? Math.min(40,time-lastFrame) : 1000/60;
    lastFrame = time;
    const gain = 1-Math.pow(.87,step/(1000/60));
    x += (tx-x)*gain;
    y += (ty-y)*gain;
    sky.style.transform = "translate3d("+x.toFixed(2)+"px,"+y.toFixed(2)+"px,0)";
    hero.style.setProperty("--vista-x",(-.31*x).toFixed(2)+"px");
    if (Math.abs(tx-x)+Math.abs(ty-y)>.08) parallax=requestAnimationFrame(follow);
  }
  function tilt(event) {
    if (event.pointerType==="touch" || !visible.has(hero) || compact.matches) return;
    const outside = event.type==="pointerleave" || event.target.closest(".notebook");
    tx=outside ? 0 : (event.clientX/window.innerWidth-.5)*30;
    ty=outside ? 0 : (event.clientY/window.innerHeight-.5)*18;
    if (!parallax) parallax=requestAnimationFrame(follow);
  }

  function configure() {
    if (motion.matches) {
      hero.addEventListener("pointermove", tilt);
      hero.addEventListener("pointerleave", tilt);
      launch.addEventListener("pointermove", pullLaunch);
      launch.addEventListener("pointerleave", resetLaunch);
      scenes.observe(hero);
      scenes.observe(story);
      for (const target of reveals) if (!played.has(target)) entrances.observe(target);
      window.addEventListener("resize", requestPaint);
      document.addEventListener("focusin", revealFocusedContent);
    } else {
      hero.removeEventListener("pointermove", tilt);
      hero.removeEventListener("pointerleave", tilt);
      cancelAnimationFrame(parallax);
      parallax=0; lastFrame=0; x=0; y=0; tx=0; ty=0;
      sky.style.removeProperty("transform");
      hero.style.removeProperty("--vista-x");
      launch.removeEventListener("pointermove", pullLaunch);
      launch.removeEventListener("pointerleave", resetLaunch);
      resetLaunch();
      scenes.disconnect();
      entrances.disconnect();
      visible.clear();
      cancelAnimationFrame(frame);
      frame = 0;
      for (const animation of animations.values()) animation.cancel();
      window.removeEventListener("scroll", requestPaint);
      window.removeEventListener("resize", requestPaint);
      document.removeEventListener("focusin", revealFocusedContent);
      hero.style.removeProperty("--hero-travel");
      stage.style.removeProperty("--source-lift");
      stage.style.removeProperty("--excerpt-lift");
    }
  }
  motion.addEventListener("change", configure);
  configure();
})();
