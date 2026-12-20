import {Tweenable} from "shifty";
import {cue} from "./cue.js";

export function mount(root) {
  const show = cue(root);
  const track = new Tweenable();
  let position = 10;
  return {
    draw(n, instant) {
      track.stop();
      if (instant) { show(position = n); return; }
      track.tween({from:{position}, to:{position:n}, duration:260, easing:"easeOutCubic",
                   render:state => show(position = state.position)});
    },
    dispose() { track.stop(); }
  };
}
