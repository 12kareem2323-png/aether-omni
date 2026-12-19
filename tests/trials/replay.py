"""Build isolated Rust release binaries and compare the exact same fixture.

Use with a checkout containing the public baseline. The trial reads source trees
only. It creates a new disposable notebook for each run and never opens a vault.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import statistics
import subprocess
import tempfile

from measure import run

BASE = "4858eb24d5660dabf07f517b8b89669cfe97f84e"
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def tree(revision, work):
    # Keep these inputs narrow. Never extract the user's notes, cache or credentials.
    rel = "core/aether-core"
    paths = ["Cargo.toml", "Cargo.lock", f"{rel}/Cargo.toml", f"{rel}/src"]
    if revision == BASE:
        files = subprocess.check_output(
            ["git", "ls-tree", "-r", "--name-only", revision, "--", *paths], cwd=ROOT, text=True
        ).splitlines()
        for name in files:
            dest = work / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(subprocess.check_output(["git", "show", revision + ":" + name], cwd=ROOT))
    else:
        for name in paths:
            src, dest = ROOT / name, work / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            if src.is_dir():
                shutil.copytree(src, dest)
            else:
                shutil.copyfile(src, dest)
    # The old API was internal. Expose it to this disposable test binary only.
    if revision == BASE:
        lib = work / rel / "src/lib.rs"
        original = lib.read_text(encoding="utf8")
        assert "\nmod page_search;" in original
        lib.write_text(original.replace("\nmod page_search;", "\npub mod page_search;"), encoding="utf8")
    dest = work / rel / "examples/replay.rs"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text((HERE/"retrieval.rs").read_text(encoding="utf8"), encoding="utf8")


def build(revision, temp, target):
    work = temp / revision
    tree(revision, work)
    # Reuse third-party build products, then preserve each example separately.
    # Pass the revision flag only to the example. Do not rebuild dependencies.
    args = ["cargo", "rustc", "-p", "aether-core", "--release", "--locked", "--example", "replay",
            "--target-dir", str(target), "--", "--check-cfg=cfg(trial_new)"]
    if revision != BASE:
        args.extend(["--cfg", "trial_new"])
    subprocess.run(args, cwd=work, check=True)
    ext = ".exe" if os.name == "nt" else ""
    return Path(shutil.copy2(target/"release"/"examples"/("replay" + ext), temp/(revision + "-replay" + ext)))


def trial():
    cli = argparse.ArgumentParser()
    cli.add_argument("output", type=Path)
    cli.add_argument("--notes", type=int, default=3000)
    cli.add_argument("--repeats", type=int, default=3)
    args = cli.parse_args()
    out = args.output.resolve()
    out.mkdir(exist_ok=True, parents=True)
    if args.notes < 120 or args.repeats < 1:
        raise SystemExit("Use at least 120 notes and one repetition.")
    records = []
    with tempfile.TemporaryDirectory(prefix="replay-", dir=out) as tmp:
        temp = Path(tmp)
        binaries = {key: build(rev, temp, out/"build") for key, rev in [("base", BASE), ("trial", "trial")]}
        match = None
        for i in range(args.repeats):
            for label in (list(binaries) if i % 2 == 0 else reversed(binaries)):
                vault = temp / f"{label}{i}"
                vault.mkdir()
                for j in range(args.notes):
                    marker = "calibrationneedle" if j == 7 else ""
                    content = (f"# Lab {j:05d} 🧰\n\n**Method** for the experiment {j%23}\n\n"
                               f"Measure the applied loads at the clamp {j%19}. {marker}\n\n"
                               "- [ ] Check with a second gauge.\n\nRecord the result in mm.\n")
                    (vault / f"chapter-{j:05d}.md").write_bytes(content.encode())
                raw = out / "report.json"
                error = out / "error.txt"
                try:
                    costs = run([binaries[label], vault, args.notes], error, raw, timeout=440)
                except subprocess.CalledProcessError:
                    print(error.read_text(errors="replace")[-900:])
                    raise
                record = json.loads(raw.read_bytes())
                signature = hashlib.sha256(json.dumps([record.pop(k) for k in
                    ("quick_results", "first_paths", "rare")], separators=(",", ":")).encode()).hexdigest()
                if match is None:
                    match = signature
                if signature != match:
                    raise ValueError("Ranked results changed. Inspect the two binaries before using timings.")
                record.update(variant=label, trial=i+1, result_sha256=signature,
                              bytes=binaries[label].stat().st_size, **costs)
                records.append(record)
                print(label, i+1, "index", round(record["index_ms"], 1), "query",
                      round(statistics.median(record["common_ms"]), 2), flush=True)
    report = {"arch": platform.machine(), "os": platform.system(), "baseline": BASE, "results": records}
    (out/"replay.json").write_text(json.dumps(report, indent=2) + "\n")
    print("AETHER_SEARCH=" + json.dumps(report, separators=(",", ":")))


if __name__ == "__main__":
    trial()
