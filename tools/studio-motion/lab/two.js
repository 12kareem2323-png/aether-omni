import Two from "two.js";

export function mount(root) {
  const scene = new Two({type:Two.Types.svg, width:300, height:96, autostart:false}).appendTo(root);
  const rail = scene.makeLine(20,67,280,67);
  rail.stroke = "#ededf3"; rail.linewidth = 4;
  const arrow = scene.makePath(0,-20,0,12,-7,5,0,12,7,5,true);
  arrow.noFill(); arrow.stroke = "#bad4ff"; arrow.linewidth = 4; arrow.cap = "round";
  return {
    draw(n) { arrow.translation.set(20+13*n,44); scene.update(); },
    dispose() { scene.pause(); scene.clear(); scene.unbind(); scene.renderer.domElement.remove(); }
  };
}
