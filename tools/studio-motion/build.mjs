import { build } from "esbuild";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { gzipSync } from "node:zlib";

// Reproducible static assets for Pages. No package manager in the website,
// no eval, no runtime download from a CDN and no imported native-app code.
const here = dirname(fileURLToPath(import.meta.url));
const output = process.env.STUDIO_DIST || resolve(here, "../../docs/assets/motion");
await mkdir(output, {recursive:true});
const lock = JSON.parse(await readFile(resolve(here, "package-lock.json")));
const notices = new Set();
for (const [entry, ceiling, allowed] of [
  ["surface", 11500, ["motion", "framer-motion", "motion-dom", "motion-utils", "tslib"]],
  ["beam", 24000, ["animejs"]],
  ["confirm", 58000, ["lottie-web"]],
  ["encode-worker", 11000, ["gifenc"]]
]) {
  const result = await build({
    absWorkingDir:here, entryPoints:["src/" + entry + ".js"], bundle:true, minify:true,
    legalComments:"none", format:"iife", platform:"browser", target:"es2021", write:false, metafile:true,
    define:{"process.env.NODE_ENV":'"production"'},
    banner:{js:"/* Aether Omni – " + entry + ". See NOTICE.txt for dependency licences. */"}
  });
  for (const path of Object.keys(result.metafile.inputs)) {
    if (!path.startsWith("node_modules/")) continue;
    const key = path.split("/")[1];
    if (!allowed.includes(key)) throw Error("Unexpected dependency in " + entry + ": " + path);
    notices.add(key);
  }
  const bytes = result.outputFiles[0].contents;
  const gzip = gzipSync(bytes, {level:9}).length;
  if (gzip > ceiling) throw Error(entry + " over its compressed size budget: " + gzip);
  if (entry !== "encode-worker" && Object.keys(result.metafile.inputs).some(key => key.includes("node_modules/gifenc/"))) throw Error("Encoding must stay in its worker");
  await writeFile(resolve(output, entry + ".js"), bytes);
  console.log(entry.padEnd(16), bytes.length, "bytes,", gzip, "gzip");
}
let license = "";
for (const key of [...notices].sort()) {
  const item = lock.packages["node_modules/" + key];
  if (!item || !item.integrity || item.license !== "MIT") throw Error("Review licence for " + key);
  const text = await readFile(resolve(here, "node_modules", key, "LICENSE.md"), "utf8");
  license += key + " " + item.version + "\n" + text.trim() + "\n\n";
}
await writeFile(resolve(output,"NOTICE.txt"),license.trimEnd() + "\n");
