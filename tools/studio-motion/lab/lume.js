import "lume/dist/core/Scene.js";
import "lume/dist/core/Element3D.js";
import "lume/dist/meshes/Box.js";
import "lume/dist/lights/AmbientLight.js";
import "lume/dist/lights/DirectionalLight.js";
import "lume/dist/behaviors/index.js";

// Lume owns a custom-element registry and a WebGL scene. Only ever run in
// this disposable local example. Keep the 2D control on low-power machines.
export function mount(root) {
  const test = document.createElement("canvas").getContext("webgl2");
  if (!test || !customElements.get("lume-box")) throw Error("3D disabled on this device.");
  test.getExtension("WEBGL_lose_context")?.loseContext();
  const scene = document.createElement("lume-scene");
  // This pinned alpha normally compiles a Solid template at runtime. Supply
  // static layer hosts here to keep the preview's no-eval policy intact.
  // Internal names are version-specific, another reason to keep this local.
  scene.template = () => {
    const host = document.createElement("div");
    host.className = "container";
    function layer(name) {
      const node = document.createElement("div");
      node.className = name;
      host.append(node);
      return node;
    }
    scene._cssLayer = layer("CSS3DLayer");
    scene._glLayer = layer("WebGLLayer");
    scene._miscLayer = layer("MiscellaneousLayer");
    return host;
  };
  scene.setAttribute("webgl", "true");
  scene.setAttribute("perspective", "440");
  scene.style.cssText = "display:block;width:300px;height:96px";
  scene.innerHTML = '<lume-ambient-light intensity="2"></lume-ambient-light>' +
    '<lume-directional-light intensity="2" position="60 -100 180"></lume-directional-light>' +
    '<lume-element3d align-point="0.5 0.5" rotation="15 16 0">' +
    '<lume-box size="260 8 16" mount-point=".5 .5 .5" position="0 20 0" color="#ededf3"></lume-box>' +
    '<lume-box size="26 26 22" mount-point=".5 .5 .5" color="#86acff"></lume-box></lume-element3d>';
  root.append(scene);
  const rod = scene.lastElementChild;
  return {
    draw(n) {
      rod.lastElementChild.setAttribute("position", (n - 10)*13+" 3 0");
      rod.setAttribute("rotation", "15 "+(7+n)+" 0");
    },
    dispose() { scene.webgl = false; scene.remove(); }
  };
}
