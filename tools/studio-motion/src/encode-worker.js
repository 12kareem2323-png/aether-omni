// No UI-thread fallback. The only input is a small integer, never note data.
import { GIFEncoder, applyPalette } from "gifenc";
importScripts(new URL("../../beam-study.js?v=1", self.location.href).href);
const W = 600, H = 336;
function frame(ctx, n) {
  const {left, right, distance, moment} = beamStudy.result(n);
  ctx.fillStyle="#171721"; ctx.fillRect(0, 0, W, H);
  ctx.lineCap="round"; ctx.lineJoin="round";
  ctx.fillStyle="#ededf3";
  ctx.textAlign="left"; ctx.font="600 22px system-ui"; ctx.fillText("Balancing a beam", 26, 36);
  ctx.textAlign="right"; ctx.font="16px system-ui";ctx.fillStyle="#c3c3cc";ctx.fillText("Aether Omni",W-26,35);
  ctx.textAlign="center";
  const line = (x,y,X,Y,width=3) => {
    ctx.beginPath(); ctx.moveTo(x,y); ctx.lineTo(X,Y); ctx.lineWidth=width; ctx.stroke();
  };
  ctx.fillStyle="#ededf3";ctx.strokeStyle="#ededf3";
  ctx.strokeRect(50,133,500,12);
  const load = 70 + n * 23;
  ctx.font="600 18px system-ui";ctx.fillText("120 N",load,74);
  line(load,84,load,125);line(load-8,115,load,125);line(load+8,115,load,125);
  ctx.font="17px system-ui";
  ctx.fillText(distance+" m from left",n<10 ? 426 : 174,109);
  for (const [x,f] of [[70,left],[530,right]]) {
    line(x-15,168,x,146,2);line(x,146,x+15,168,2);line(x-15,168,x+15,168,2);
    if (x===530) {
      for (const pos of [-9,0,9]) {ctx.beginPath();ctx.arc(x+pos,173,3,0,2*Math.PI);ctx.stroke();}
    } else line(x-18,173,x+18,173,2);
    line(x,183,x,195+f*.32);line(x-6,191,x,183);line(x+6,191,x,183);
    ctx.fillText(f+" N",x,253);
  }
  ctx.fillStyle="#c3c3cc"; ctx.strokeStyle="#70707d";
  ctx.fillText("2 m",300,189);line(122,183,263,183,1);line(337,183,478,183,1);
  ctx.fillText("Moments about the left support",300,224);
  ctx.fillStyle="#ededf3";ctx.font="600 19px system-ui";
  ctx.fillText("120 N × "+distance+" m = "+moment+" N·m",300,254);
  ctx.font="16px system-ui";ctx.fillStyle="#c3c3cc";ctx.fillText("Simply supported. Beam weight ignored.",300,310);
}
self.onmessage = ({data}) => {
  try {
    const start = data.tick;
    beamStudy.result(start);
    const dest = start <= 10 ? 18 : 2, dir = Math.sign(dest-start);
    const steps = Array.from({length:Math.abs(dest-start)+1}, (_,i) => start+dir*i);
    steps.push(...steps.slice(1,-1).reverse());
    const context = new OffscreenCanvas(W,H).getContext("2d",{willReadFrequently:true,alpha:false});
    const gif = GIFEncoder(), palette = [[23,23,33],[30,30,42],[70,70,83],[112,112,125],
      [145,145,159],[168,168,181],[195,195,204],[214,214,221],[237,237,243]];
    let complete = 0;
    for (const tick of steps) {
      frame(context,tick);
      const pixels = context.getImageData(0,0,W,H).data;
      gif.writeFrame(applyPalette(pixels,palette),W,H,{
        palette, delay:tick===start||tick===dest||tick===10?850:125,repeat:0});
      self.postMessage({progress:Math.floor(100 * ++complete / steps.length)});
    }
    gif.finish();
    const bytes = gif.bytes();
    self.postMessage({bytes,frames:steps.length},[bytes.buffer]);
  } catch { self.postMessage({error:true}); }
};
