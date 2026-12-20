// One editable recipe. Both checked-in clients work without Node installed.
import { readFile, writeFile } from "node:fs/promises";
const source = new URL("./timing.json", import.meta.url);
const tokens = JSON.parse(await readFile(source));
const apple = new URL("../../apps/apple/Demo/StudioTiming.swift", source);
const desk = new URL("../../docs/motion-preference.js", source);
const check = process.argv.includes("--check");
const fields = obj => Object.entries(obj);
const assert = (ok, name) => { if (!ok) throw Error("Bad motion token " + name); };
for (const [k,v] of fields(tokens.durations)) assert(Number.isInteger(v) && v >= 30 && v <= 800,k);
for (const [k,v] of fields(tokens.distance)) assert(Number.isInteger(v) && v >= 0 && v <= 24,k);
assert(tokens.ease.length === 4 && tokens.ease.every(x => Number.isFinite(x) && x>=0 && x<=1), "ease");
assert(tokens.spring.bounce >= 0 && tokens.spring.bounce <= .25,"bounce");
assert(tokens.pressScale >= .9 && tokens.pressScale <= 1,"pressScale");
const label = "// Generated from tools/studio-motion/timing.json with node timing.mjs.";
const swift = [
  label,
  "import SwiftUI", "",
  "enum StudioTiming {",
  ...fields(tokens.durations).map(([k,v])=>"    static let "+k+" = "+v+" / 1000.0"),
  ...fields(tokens.distance).map(([k,v])=>"    static let "+k+": CGFloat = "+v),
  "    static let pressScale: CGFloat = "+tokens.pressScale,
  "    static let bounce: Double = "+tokens.spring.bounce,
  "    static var spring: Animation { .spring(duration: settle, bounce: bounce) }",
  "    static func out(_ duration: Double) -> Animation {",
  "        .timingCurve("+tokens.ease.join(", ")+", duration: duration)",
  "    }",
  "}", ""
].join("\n");
const old = await readFile(desk, "utf8");
const start = "// begin shared timing", end = "// end shared timing";
if (!old.includes(start) || !old.includes(end)) throw Error("Cannot find timing block");
const js = [
  start, "  "+label,
  "  const timing = Object.freeze({",
  ...fields(tokens).map(([k,v])=>"    "+k+": "+(typeof v === "number" ? v : "Object.freeze("+JSON.stringify(v)+")")+","),
  "  });", "  "+end
].join("\n");
const update = old.slice(0,old.indexOf(start)) + js + old.slice(old.indexOf(end)+end.length);
for (const [file, body] of [[desk,update],[apple,swift]]) {
  if (check) {
    if ((await readFile(file,"utf8")) !== body) throw Error("Outdated "+file.pathname+". Run node tools/studio-motion/timing.mjs");
  } else {
    await writeFile(file,body);
  }
}
