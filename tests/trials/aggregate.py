"""Summarise raw Aether trials. Only numerical records leave the run directory."""
import argparse
from collections import defaultdict
from hashlib import sha256
import json
from pathlib import Path
import statistics


def groups(rows, label):
    result = defaultdict(list)
    for item in rows:
        result[item[label]].append(item)
    return result


def median(rows, name):
    return round(statistics.median(row[name] for row in rows), 5)


def stats(rows):
    return dict(count=len(rows), wall_s=round(sum(r["wall"] for r in rows), 4),
                cpu_s=round(sum(r["cpu"] for r in rows), 4), max_rss_bytes=max(r["rss"] for r in rows))


def speech(rows):
    modes = groups(rows, "variant")
    result = {}
    samples = sorted((r["clip"], r["ms"]) for r in rows if r["variant"] == "base")
    assert samples
    for key, records in modes.items():
        assert sorted((r["clip"], r["ms"]) for r in records) == samples
        for r in records:
            assert r["errors"] == r["ins"] + r["sub"] + r["deleted"]
        result[key] = summary = {**stats(records), "invalid": sum(r["invalid"] for r in records)}
        for section in ("physics", "reading", "combined", "non_speech"):
            if section == "combined":
                which = [r for r in records if r["words"]]
            elif section == "non_speech":
                which = [r for r in records if not r["words"]]
            else:
                which = [r for r in records if r["clip"].startswith(section)]
            if not which:
                continue
            words = sum(r["words"] for r in which)
            errors = sum(r["errors"] for r in which)
            # Only matched segment starts have a comparable reference timestamp.
            delta = [x for r in which for x in r["delta"]]
            summary[section] = dict(**stats(which), words=words, errors=errors,
                seconds=round(sum(r["ms"] for r in which) / 1000, 3),
                wer_percent=round(100 * errors / words, 3) if words else None,
                aligned_starts=len(delta), all_starts=sum(r["nstarts"] for r in which),
                median_abs_start_ms=statistics.median(delta) if delta else None,
                p95_abs_start_ms=round(statistics.quantiles(delta, n=20, method="inclusive")[-1], 2) if len(delta)>1 else None)
    return result


def retrieval(report):
    result = {key: report[key] for key in ("arch", "os", "baseline")}
    data = report["results"]
    signatures = set(row["result_sha256"] for row in data)
    assert len(signatures) == 1 and all(row["external_edit"] and row["position_checks"] == 6 for row in data)
    result["result_sha256"] = signatures.pop()
    for mode, runs in groups(data, "variant").items():
        durations = {}
        for key in ["common_ms", "quick_ms", "resolve_ms"]:
            flat = [x for row in runs for x in row[key]]
            durations[key] = round(statistics.median(flat), 6)
        for key in ("index_ms", "unchanged_ms", "catalogue_ms", "wall", "cpu"):
            durations[key] = median(runs, key)
        result[mode] = dict(trials=len(runs), notes=runs[0]["notes"], max_rss_bytes=max(r["rss"] for r in runs),
                            positions=sum(r["position_checks"] for r in runs), **durations)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("speech", "holdout", "speech-windows", "search", "search-windows", "ink", "rank"):
        parser.add_argument("--" + key, required=True, type=Path)
    args = parser.parse_args()
    inputs = {name: path.read_bytes() for name, path in vars(args).items()}
    parsed = {key: json.loads(content) for key, content in inputs.items()}
    report = {"sha256": {name: sha256(content).hexdigest() for name, content in inputs.items()}}
    for key in ("speech", "holdout", "speech_windows"):
        report[key] = speech(parsed[key])
    for key in ("search", "search_windows"):
        report[key] = retrieval(parsed[key])
    report["ink"] = {}
    for row in parsed["ink"]:
        report["ink"].setdefault(row["variant"], {})[row["rate"]] = {
            k: row[k] for k in ("events", "cycles", "output_samples", "mean_us_per_point", "p95_error_pt",
                                "line_y_rms_pt", "final_live_error_pt", "mean_pressure_error", "rss", "wall", "cpu")
        }
    report["rank_us"] = {}
    for size, rows in groups(parsed["rank"], "size").items():
        assert len({row["checksum"] for row in rows}) == 1
        report["rank_us"][size] = {name: median(batch, "us") for name, batch in groups(rows, "method").items()}
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
