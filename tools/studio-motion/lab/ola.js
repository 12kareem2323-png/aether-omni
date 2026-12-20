import Ola from "ola";
import {cue} from "./cue.js";

export function mount(root) {
  const show = cue(root);
  let value = Ola({position:10}, 260), frame;
  function stop() { cancelAnimationFrame(frame); }
  return {
    draw(n, instant) {
      stop();
      if (instant) { value = Ola({position:n}, 260); show(n); return; }
      value.set({position:n});
      const end = performance.now()+260;
      function read(time) {
        if (time >= end) { show(n); return; }
        show(value.position);
        frame = requestAnimationFrame(read);
      }
      frame = requestAnimationFrame(read);
    },
    dispose:stop
  };
}
