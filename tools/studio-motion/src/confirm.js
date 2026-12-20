// Only one hand-authored checkmark. No external images, expressions or
// per-user content enters the renderer. There is always a plain text status.
import player from "lottie-web/build/player/lottie_light";
const cubic = {i:{x:[.4],y:[1]},o:{x:[.18],y:[.67]}};
const check = {
  v:"5.12.0", fr:60, ip:0, op:38, w:32, h:32, assets:[],
  layers:[{ddd:0,ind:1,ty:4,nm:"Ready",sr:1,ip:0,op:38,st:0,bm:0,
    ks:{o:{a:0,k:100},r:{a:0,k:0},p:{a:0,k:[0,0,0]},a:{a:0,k:[0,0,0]},s:{a:0,k:[100,100,100]}},
    shapes:[
      {ty:"sh",ks:{a:0,k:{i:[[0,0],[0,0],[0,0]],o:[[0,0],[0,0],[0,0]],v:[[4,16],[12,24],[28,7]],c:false}}},
      {ty:"st",c:{a:0,k:[1,1,1,1]},o:{a:0,k:100},w:{a:0,k:3.5},lc:2,lj:2},
      {ty:"tm",s:{a:0,k:0},e:{a:1,k:[{...cubic,t:0,s:[0],e:[100]},{t:26,s:[100]}]},o:{a:0,k:0},m:1}
    ]}]
};
window.AetherMotion.confirm = host => {
  const animation = player.loadAnimation({container:host,renderer:"svg",loop:false,
    autoplay:false,animationData:structuredClone(check),rendererSettings:{progressiveLoad:false}});
  animation.play();
  return () => animation.destroy();
};
