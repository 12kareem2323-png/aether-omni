// Run against a local copy of the pinned source under Node 24. No packages are installed.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { join } from "node:path";
const [cycles, source] = process.argv.slice(2);
const { getStrokePoints } = await import(pathToFileURL(join(source, "getStrokePoints.ts")));
const { getStrokeOutlinePoints } = await import(pathToFileURL(join(source, "getStrokeOutlinePoints.ts")));
const input = readFileSync(0, "utf8").trim().split(/\r?\n/).map(line => {
  const [x, y, , pressure] = line.split(" ").map(Number);
  return [x, y, pressure];
});
const options = {size: 0, simulatePressure: false, streamline: 0.5, last: false};
// Disable initial distance suppression to get one centre per event.
// Time just the centreline separately. Outline conversion is extra work.
let output, checksum = 0;
const start = performance.now();
for (let n = 0; n < +cycles; ++n) {
  output = getStrokePoints(input, options);
  checksum += output[n % output.length].point[0];
}
const seconds = (performance.now() - start) / 1000;
const outline = getStrokeOutlinePoints(output, {...options, size: 3.5, last: true});
if (!Number.isFinite(checksum) || !outline.flat().every(Number.isFinite)) process.exit(2);
console.log(seconds, output.length, outline.length);
for (const {point: [x, y], pressure} of output) console.log(x, y, pressure);
