import {build} from "esbuild";
import {fileURLToPath} from "node:url";
import {dirname, resolve} from "node:path";
import {mkdir, readFile, writeFile} from "node:fs/promises";
import {gzipSync} from "node:zlib";
import {tools} from "../catalogue.mjs";

// This is a local comparison only. Never output lab scripts into docs or an app.
const base = dirname(fileURLToPath(import.meta.url));
const dist = resolve(base, "dist");
const text = name => readFile(resolve(base,name),"utf8");
const core = JSON.parse(await text("../package-lock.json")).packages;
const lab = JSON.parse(await text("package-lock.json")).packages;
await mkdir(dist, {recursive:true});
const example = await text("preview.html");
const escape = s => s.replaceAll("</script","<\\/script");
for (const item of tools) {
  const key = "node_modules/"+item.dependency;
  const dep = (item.adapter ? lab : core)[key];
  if (dep) item.version = dep.version;
  if (!item.adapter) continue;
  if (!dep?.integrity || !/^[a-z]+$/.test(item.adapter)) throw Error(item.name+" is not pinned");
  const built = await build({
    absWorkingDir:base, entryPoints:["sandbox.js"], write:false, bundle:true,
    alias:{"preview-engine":resolve(base,item.adapter+".js")},
    // Lume imports individual Three source files. Resolve the add-ons' bare
    // "three" to that same module graph so constructors are not duplicated.
    plugins: item.adapter !== "lume" ? [] : [{
      name:"one-three-runtime",
      setup(service) {
        service.onResolve({filter:/^three$/}, () => ({path:resolve(base,"node_modules/three/src/Three.js")}));
      }
    }],
    target:"es2022", format:"esm", platform:"browser", legalComments:"inline",
    minify:true, define:{"process.env.NODE_ENV":'"production"'}
  });
  const bytes = built.outputFiles[0].contents;
  item.kib = (gzipSync(bytes,{level:9}).length / 1024).toFixed(1);
  await writeFile(resolve(dist,item.adapter+".html"),example.replace("/*preview*/",() => escape(built.outputFiles[0].text)));
  console.log(item.name, item.kib, "KiB gzip");
}
const page = (await text("lab.html"))
  .replace("/*catalogue*/",() => "const tools="+escape(JSON.stringify(tools))+";");
const script = await text("browse.js");
await writeFile(resolve(dist,"index.html"),page.replace("/*interactive*/",() => escape(script)));
