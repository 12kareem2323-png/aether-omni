import { animate } from "animejs";

// Only interpolate the position. Every output is recalculated from the same
// integer distance as the native slider, never independently interpolated.
window.AetherMotion.beam = (start, update, finish) => {
  let stopped = false, current;
  const frame = {tick:start};
  const stops = start === 10 ? [5,15,10] : [10,start];
  function next() {
    if (stopped) return;
    if (!stops.length) return finish();
    const target = stops.shift();
    current = animate(frame, {
      tick:target, duration:Math.max(4,Math.abs(target - frame.tick))*deskMotion.timing.durations.step, ease:"inOutSine",
      onUpdate:() => { if (!stopped) update(Math.round(frame.tick)); },
      onComplete:() => { if (!stopped) { update(target); next(); } }
    });
  }
  next();
  return () => { stopped = true; current?.cancel(); };
};
