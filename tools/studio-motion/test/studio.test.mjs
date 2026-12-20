import {test} from "node:test";
import assert from "node:assert/strict";
import {readFile, readdir} from "node:fs/promises";
import vm from "node:vm";
import {gzipSync} from "node:zlib";
import {tools} from "../catalogue.mjs";

const read = name => readFile(new URL("../"+name, import.meta.url),"utf8");
const site = name => read("../../docs/"+name);
const runtime = vm.createContext({});
vm.runInContext(await site("beam-study.js"), runtime);
const model = vm.runInContext("beamStudy",runtime);

test("17 positions preserve moments, force balance, whiteboard coordinates and Markdown", () => {
  const guides = new Map();
  model.register(guides);
  assert.equal(guides.size,17);
  for (let step=2; step<=18; ++step) {
    const solution = model.result(step);
    const {left,right,distance,moment,key} = solution;
    assert.equal(distance, (step/10).toFixed(1));
    assert.equal(left+right,120);
    assert.equal(right*20,120*step);
    assert.equal(moment,2*right);
    assert.equal(model.result(20-step).right,left);
    const [question, board, working] = model.note(solution);
    assert.ok(question.includes(distance+" m"));
    assert.equal(board.diagram,key);
    assert.equal(board.type,"whiteboard");
    assert.deepEqual(Array.from(board.strokes),[]);
    assert.ok(working.includes("120 N × "+distance+" m = "+moment+" N·m"));
    assert.ok(working.includes(moment+" N·m ÷ 2 m = "+right+" N"));
    assert.ok(working.includes("120 N − "+right+" N = "+left+" N"));
    assert.equal(working.match(/^- \[ \]/gm).length,2);
    const shapes = [], labels = [];
    guides.get(key).draw({shape:(...x)=>shapes.push(x),label:text=>labels.push(text)});
    const arrows = shapes.filter(([type])=>type==="arrow");
    assert.deepEqual(arrows.map(([,x])=>x),[100+20*step,100,500]);
    assert.ok(arrows.every(([,x,,end])=>x===end));
    assert.ok(arrows[0][2]<arrows[0][4] && arrows.slice(1).every(a => a[2]>a[4]));
    assert.ok(labels.includes(left+" N") && labels.includes(right+" N"));
  }
});

test("invalid or fractional load positions cannot enter a GIF or answer", () => {
  for (const n of [-1,1,19,1.5,4.8,NaN,Infinity,undefined,null,"10",{}])
    assert.throws(()=>model.result(n),/Outside this beam/);
});

test("the 15 catalogued tools have explicit boundaries and lockfile-backed adapters", async () => {
  assert.deepEqual(tools.map(t=>t.id), Array.from({length:15},(_,i)=>i+1));
  const core = JSON.parse(await read("package-lock.json")).packages;
  const lab = JSON.parse(await read("lab/package-lock.json")).packages;
  const required = ["motion","animejs","lottie-web","gifenc"];
  const installed = Object.keys(core[""].devDependencies);
  assert.deepEqual(installed.sort(),[...required,"esbuild"].sort());
  assert.equal(tools.filter(t=>t.adapter).length,6);
  for (const t of tools) {
    assert.ok(["CORE","FEATURE-SCOPED","DEFER","BUILD/CI-ONLY"].includes(t.verdict));
    assert.ok(["node/CLI","python","worker","browser"].includes(t.runtime));
    assert.ok(t.role && t.boundary && t.score>=1 && t.score<=10);
    if (t.repo) assert.match(t.repo,/^[\w.-]+\/[\w.-]+$/);
    if (t.adapter || required.includes(t.dependency)) {
      const manifest = t.adapter ? lab : core;
      const dependency = manifest["node_modules/"+t.dependency];
      assert.equal(dependency.version,manifest[""].devDependencies[t.dependency]);
      assert.match(dependency.integrity,/^sha512-/);
      if (t.adapter) assert.match(await read("lab/"+t.adapter+".js"),/export function mount/);
    }
    if ([1,4,5].includes(t.id)) assert.equal(t.verdict,"BUILD/CI-ONLY");
  }
  assert.equal(tools[8].runtime,"worker");
  assert.equal(tools[13].verdict,"DEFER");
  assert.equal(tools[13].repo,null);
  for (const name of ["affinity","@createjs/tweenjs","remotion","@motion-canvas/core","manim"]) {
    assert.ok(!core["node_modules/"+name] && !lab["node_modules/"+name]);
  }
});

test("Pages ships four bounded enhancements, no experimental framework or initial worker", async () => {
  const base = new URL("../../../docs/assets/motion/",import.meta.url);
  const sizes = {"surface.js":11500,"beam.js":24000,"confirm.js":58000,"encode-worker.js":11000};
  assert.deepEqual((await readdir(base)).filter(f=>!f.startsWith(".")).sort(),["NOTICE.txt",...Object.keys(sizes)].sort());
  for(const [name,max] of Object.entries(sizes)) {
    const bytes = await readFile(new URL(name,base));
    assert.ok(gzipSync(bytes,{level:9}).length<=max, name);
  }
  const html = await site("index.html");
  assert.doesNotMatch(html,/\b(?:href|src)=["'][^"']*(?:assets\/motion|studio-motion\/lab|node_modules|unpkg\.com|jsdelivr\.net)/);
  const main = await site("studio.js");
  assert.match(main,/new Worker\("assets\/motion\/encode-worker\.js/);
  assert.match(main,/\.postMessage\(\{tick\}\)/);
  assert.doesNotMatch(main,/gifenc|GIFEncoder|OffscreenCanvas\(/);
  const notice = await site("assets/motion/NOTICE.txt");
  for (const pkg of ["motion","animejs","lottie-web","gifenc"]) assert.ok(notice.includes(pkg+" "));
});

test("worker rejects unexpected data even if the UI is bypassed", async () => {
  const events = [];
  const scope = {URL, importScripts:()=>{}, beamStudy:model,
    self:{location:{href:"https://localhost/assets/motion/encode-worker.js"}, postMessage:v=>events.push(v)}};
  vm.runInNewContext(await site("assets/motion/encode-worker.js"),scope);
  for (const data of [{tick:0},{tick:19},{tick:"private note"},null]) {
    scope.self.onmessage({data});
    assert.equal(events.pop().error,true);
  }
});
