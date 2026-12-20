// This is the modern tween.js package. No CreateJS global or automatic clock.
import {Tween, Easing} from "@tweenjs/tween.js";
import {cue} from "./cue.js";

export function mount(root) {
  const show = cue(root), state = {position:10};
  let move, frame;
  function stop() { cancelAnimationFrame(frame); move?.stop(); }
  function run(time) {
    if (move.update(time)) frame = requestAnimationFrame(run);
  }
  return {
    draw(n, instant) {
      stop();
      if (instant) { show(state.position = n); return; }
      move = new Tween(state).to({position:n}, 260).easing(Easing.Cubic.Out)
        .onUpdate(() => show(state.position)).start(performance.now());
      frame = requestAnimationFrame(run);
    },
    dispose:stop
  };
}
