"""Offline retrieval audit. Explicit synthetic fixtures only, never a live vault."""
import argparse
from collections import Counter
import json
from pathlib import Path
import statistics
import sys
from time import perf_counter

from measure import run


def bm25(cases):
    """Run in a child process so we count the interpreter and native arrays."""
    import bm25s

    docs = cases["documents"]
    tokens = bm25s.tokenize([d["text"] for d in docs], show_progress=False)
    engine = bm25s.BM25()
    engine.index(tokens, show_progress=False)
    rows = []
    for query in cases["queries"]:
        start = perf_counter()
        parts = bm25s.tokenize([query["text"]], return_ids=False, show_progress=False)[0]
        hits = []
        if parts:
            scores = engine.get_scores(parts)
            order = sorted(range(len(docs)), key=lambda i: (-scores[i], docs[i]["id"]))
            hits = [docs[i]["id"] for i in order if scores[i] > 0]
        rows.append({"group": query["type"], "hits": hits, "duration": perf_counter() - start})
    return rows


def summarise(rows, cases):
    assert len(rows) == len(cases["queries"])
    totals = {}
    durations = []
    ids = {entry["id"] for entry in cases["documents"]}
    for row, q in zip(rows, cases["queries"]):
        assert row["group"] == q["type"]
        target = q["target"]
        hits = row["hits"]
        assert set(hits).issubset(ids) and len(hits) == len(set(hits))
        group = totals.setdefault(q["type"], Counter())
        group["cases"] += 1
        if "allowsGeneration" in row:
            group["eligible_for_generation"] += row["allowsGeneration"]
            group["source_only"] += row["sourceOnly"]
        if "leads" in row:
            group["leads"] += bool(row["leads"])
            group["correct_leads"] += target in row["leads"]
        if target:
            assert target in ids
            rank = hits.index(target) + 1 if target in hits else None
            if "rank" in row:
                assert row["rank"] == rank
            group["first"] += rank == 1
            group["top3"] += rank in (1, 2, 3)
        else:
            group["false_candidates"] += bool(hits)
        durations.append(row["duration"] * 1000)
    result = {"groups": totals, "first_ms": round(durations[0], 3),
              "median_ms": round(statistics.median(durations[1:]), 3),
              "p95_ms": round(statistics.quantiles(durations[1:], n=20, method="inclusive")[-1], 3)}
    if "verified" in rows[0]:
        result["evidence"] = {k: sum(r[k] for r in rows) for k in ("verified", "literal", "exactLocation")}
        result["returned_pages"] = sum(len(r["hits"]) for r in rows)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("result", type=Path, nargs="?")
    parser.add_argument("--swift", type=Path)
    parser.add_argument("--resources", type=Path)
    parser.add_argument("--cases", type=Path, default=Path(__file__).with_name("study-cases.json"))
    parser.add_argument("--bm25-child", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--repeats", default=2, type=int)
    args = parser.parse_args()
    cases = json.loads(args.cases.read_text(encoding="utf-8"))
    if args.bm25_child:
        print(json.dumps(bm25(cases)))
        return
    if not args.result or not args.swift or not args.resources or args.repeats < 1:
        parser.error("Specify a new result directory, --swift, --resources and at least one repeat")
    root = args.result.resolve()
    root.mkdir(parents=True, exist_ok=False)
    jobs = {
        "literal": [args.swift, "literal", args.cases],
        "semantic": [args.swift, "semantic", args.cases, args.resources],
        "bm25s": [sys.executable, Path(__file__).resolve(), "--cases", args.cases, "--bm25-child"],
    }
    all_runs = []
    for trial in range(args.repeats):
        for engine in list(jobs)[::1 if trial % 2 == 0 else -1]:
            name = root / f"{engine}-{trial}"
            out = name.with_suffix(".json")
            metrics = run(jobs[engine], name.with_suffix(".err"), out, timeout=600)
            summary = summarise(json.loads(out.read_text()), cases)
            item = dict(trial=trial, engine=engine, **metrics, **summary)
            print(json.dumps(item), flush=True)
            all_runs.append(item)
    (root / "results.json").write_text(json.dumps(all_runs, indent=2) + "\n")


if __name__ == "__main__":
    main()
