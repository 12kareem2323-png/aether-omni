"""Deterministic centreline replay. No digitiser, GPU or display latency is inferred."""
from pathlib import Path
import argparse
import json
import math
import random
import re
import statistics as stats
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from measure import run

HERE = Path(__file__).resolve().parent


def trace(rate):
    # Six seconds, alternating line, corner, and loop with known clean coordinates.
    rand = random.Random(3912)
    rows, clean = [], []
    for i in range(rate * 6 + 1):
        t = i / rate
        if t <= 2:
            point = (40 + t * 80, 80)
        elif t <= 3:
            point = (200, 80 + (t - 2) * 200)
        elif t <= 4:
            point = (200 + (t - 3) * 200, 280)
        else:
            angle = math.pi * (t - 4)
            point = (400 + 80 * math.sin(angle), 200 + 80 * math.cos(angle))
        x, y = [v + rand.gauss(0, .52) for v in point]
        p = .51 + .33 * math.sin(t * 2)
        rows.append((x, y, t, p))
        clean.append(point)
    return rows, clean


def run_case(args, dataset, cycles, tmp):
    raw, clean = dataset
    source = tmp / "stroke.txt"
    source.write_text("".join(" ".join(map(str, row)) + "\n" for row in raw))
    metrics = run([args[0], *args[1:]], tmp/"error", tmp/"output", stdin=source)
    lines = (tmp/"output").read_text().splitlines()
    elapsed, count, *extra = map(float, lines[0].split())
    seen = [tuple(map(float, line.split())) for line in lines[1:]]
    if len(seen) != len(raw):
        raise ValueError((args[0], len(seen), len(raw)))
    pressure = [abs(a[2] - b[3]) for a, b in zip(seen, raw)]
    errors = [math.dist(a[:2], b) for a, b in zip(seen, clean)]
    wobble = [abs(row[1]-80) for row, truth in zip(seen, raw) if .2 < truth[2] < 1.95]
    metrics.update(
        mean_us_per_point=round(elapsed * 1e6 / (cycles * len(raw)), 5),
        output_samples=int(count), events=len(raw),
        p95_error_pt=round(stats.quantiles(errors, n=20)[18], 4),
        line_y_rms_pt=round(math.sqrt(stats.mean(y*y for y in wobble)), 4),
        final_live_error_pt=round(math.dist(raw[-1][:2], seen[-1][:2]), 4),
        mean_pressure_error=round(stats.mean(pressure), 6))
    if "node" in str(args[0]):
        metrics["outline_vertices"] = int(extra[0])
    return metrics


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("binaries", type=Path)
    cli.add_argument("perfect_source", type=Path)
    cli.add_argument("--cycles", type=int, default=800)
    cli.add_argument("--repeats", type=int, default=3)
    args = cli.parse_args()
    out = args.binaries.resolve()
    target = out / "typescript"
    target.mkdir(exist_ok=True)
    (target/"package.json").write_text('{"type":"module"}')
    for path in args.perfect_source.glob("*.ts"):
        (target/path.name).write_text(re.sub(r"from '(\./\w+)'", r"from '\1.ts'", path.read_text()))
    results = []
    programs = {
        "Velin": [out / "live", args.cycles],
        "Ink modeler": [out / "modeler", args.cycles],
        "perfect-freehand": ["node", HERE/"perfect.mjs", args.cycles, target],
    }
    for rate in [60, 120, 240]:
        dataset = trace(rate)
        for n in range(args.repeats):
            for name in (list(programs) if n % 2 == 0 else reversed(programs)):
                row = run_case(programs[name], dataset, args.cycles, out)
                results.append(dict(rate=rate, variant=name, trial=n+1, cycles=args.cycles, **row))
    (out/"ink.json").write_text(json.dumps(results, indent=2) + "\n")
    for name in programs:
        rows = [row for row in results if row["variant"] == name and row["rate"] == 120]
        print(name, {k: stats.median(r[k] for r in rows) for k in
                     ["p95_error_pt", "line_y_rms_pt", "mean_us_per_point", "output_samples", "rss"]})


if __name__ == "__main__":
    main()
