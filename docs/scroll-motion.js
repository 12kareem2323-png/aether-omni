(() => {
  const motion = matchMedia("screen and (prefers-reduced-motion: no-preference)");
  const compact = matchMedia("(max-width: 600px), (max-height: 500px)");
  const hero = document.querySelector(".hero");
  const launch = document.querySelector(".demo-launch");
  const story = document.querySelector(".file-story");
  const stage = document.querySelector(".file-stage");
  const reveals = document.querySelectorAll(
    ".section-intro, .explorer, .feature-grid article, .roadmap-list article, .faq-grid, .download-grid"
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

  const entrances = new IntersectionObserver(entries => {
    if (!motion.matches) return;
    for (const {target, isIntersecting} of entries) {
      if (!isIntersecting || played.has(target)) continue;
      played.add(target);
      entrances.unobserve(target);
      if (!target.animate || target.matches(":focus-within, :target")) continue;
      const animation = target.animate(
        [{opacity: .76, transform: "translateY(18px)"}, {opacity: 1, transform: "none"}],
        {duration: 510, easing: "cubic-bezier(.2,.75,.25,1)"}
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

  function pullLaunch(event) {
    if (event.pointerType === "touch") return;
    const rect = launch.getBoundingClientRect();
    launch.style.setProperty("--pull-x", ((event.clientX - rect.left) / rect.width - .5) * 12 + "px");
    launch.style.setProperty("--pull-y", ((event.clientY - rect.top) / rect.height - .5) * 8 + "px");
  }
  function resetLaunch() {
    launch.style.removeProperty("--pull-x");
    launch.style.removeProperty("--pull-y");
  }

  function configure() {
    if (motion.matches) {
      launch.addEventListener("pointermove", pullLaunch);
      launch.addEventListener("pointerleave", resetLaunch);
      scenes.observe(hero);
      scenes.observe(story);
      for (const target of reveals) if (!played.has(target)) entrances.observe(target);
      window.addEventListener("resize", requestPaint);
      document.addEventListener("focusin", revealFocusedContent);
    } else {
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
