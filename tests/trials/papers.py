"""Dense public paper and reproducible lab sheets. No user documents or network calls.
Usage: python papers.py OUTPUT --swift /path/to/Documents --paper /path/to/attention.pdf
Version 7 of https://arxiv.org/pdf/1706.03762 is read locally, never re-published.
"""
import argparse
from hashlib import sha256
import io
import json
from pathlib import Path
import re
import shutil
import subprocess

from measure import run

# One independent probe on each page, selected in a PDF reader before running unpdf.
# A false positive elsewhere in the text counts against the page score.
TERMS = ("attribution introduction stacked divide concatenated inject translations ensemble "
         "perplexities discriminative gulcehre santorini registration anaphora behaviour").split()
PAPER = "bdfaa68d8984f0dc02beaca527b76f207d99b666d31d1da728ee0728182df697"
TOPICS = ["Cantilever", "Oscillator", "Spectrometer", "Dynamometer"]


def fixtures(root):
    from reportlab.pdfgen import canvas
    from reportlab.lib.utils import ImageReader
    import pypdfium2

    # Each generated page is a known transcript. Render once per case to
    # offer identical pixels to both standalone recognition engines.
    truth, scans = [], []
    pages = (612, 792)
    dense = canvas.Canvas(str(root / "dense.pdf"), pagesize=pages, invariant=1)
    scanned = canvas.Canvas(str(root / "scanned.pdf"), pagesize=pages, invariant=1)
    mixed = canvas.Canvas(str(root / "mixed.pdf"), pagesize=pages, invariant=1)
    for i, topic in enumerate(TOPICS):
        lines = [f"{topic} observations", "Take the zero reading before loading the beam."]
        for n in range(1, 13):
            load = (n * (i + 1) * 3.125)
            drop = load * 0.032
            lines.extend([f"Run {n}. Applied force {load:.3f} N at {125 + 10 * i} mm from the clamp.",
                          f"Displacement {drop:.2f} mm. Gauge offset -0.015 mm. Read again after 60 s.",
                          f"Load cell {i+1} recorded {load + 0.001:.3f} N. Retain the unrounded value."])
        lines += ["Results are illustrative for a reading exercise.", "Do not use these values for design."]
        truth.append("\n".join(lines))
        def draw(c):
            for k, line in enumerate(lines):
                c.setFont("Helvetica-Bold" if k == 0 else ("Helvetica" if i % 2 == 0 else "Times-Roman"),
                          16 if k == 0 else [11.0, 10.0, 9.0, 8.5][i])
                c.drawString(45, 748 - 17 * k, line)
            c.showPage()
        draw(dense)
        only = io.BytesIO()
        page = canvas.Canvas(only, pagesize=pages, invariant=1)
        draw(page)
        page.save()
        image = root / f"print-{i}.png"
        with pypdfium2.PdfDocument(only.getvalue()) as rendered:
            rendered[0].render(scale=[2.75, 2., 1.5, 1.25][i]).to_pil().save(image)
        scans.append(image)
        for c in [scanned, mixed]:
            if c == mixed and i % 2 == 0:
                draw(c)
            else:
                c.drawImage(ImageReader(str(image)), 0, 0, width=pages[0], height=pages[1])
                c.showPage()
    for c in dense, scanned, mixed:
        c.save()
    return scans, truth


def score(reference, actual):
    import jiwer
    def words(s):
        return " ".join(re.findall(r"\w+(?:\.\d+)?", s.casefold()))
    def values(s):
        return " ".join(re.findall(r"[+-]?\d+(?:\.\d+)?", s.replace("−", "-")))
    def units(s):
        return " ".join(x + u for x, u in re.findall(
            r"([+-]?\d+(?:\.\d+)?)\s*(mm|N|s)\b", s.replace("−", "-")))
    total = {}
    for key, convert in (("words", words), ("values", values), ("units", units)):
        expected = convert(reference)
        result = jiwer.process_words(expected, convert(actual))
        total[key] = [result.deletions + result.insertions + result.substitutions, len(expected.split())]
    return total


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--swift", type=Path, required=True)
    parser.add_argument("--paper", type=Path, required=True)
    parser.add_argument("--repeats", type=int, default=2)
    args = parser.parse_args()
    assert sha256(args.paper.read_bytes()).hexdigest() == PAPER
    root = args.root.resolve()
    root.mkdir(parents=True, exist_ok=True)
    swift = args.swift.resolve()
    tesseract = shutil.which("tesseract")
    assert tesseract
    pix, truth = fixtures(root)
    rows = []
    for attempt in range(args.repeats):
        for i, image in enumerate(pix):
            bins = {"vision": [swift, image, "image"],
                    "tesseract": [tesseract, image, "stdout", "-l", "eng", "--psm", "6"]}
            for label in list(bins)[::1 if (i + attempt) % 2 == 0 else -1]:
                key = root / f"{label}-{i}-{attempt}"
                output = key.with_suffix(".txt")
                cost = run(bins[label], key.with_suffix(".err"), output)
                result = score(truth[i], output.read_text())
                rows.append(dict(case="image", page=i+1, engine=label, trial=attempt+1, **cost, **result))
    for item, terms in (("attention", TERMS), ("dense", TOPICS), ("scanned", TOPICS), ("mixed", TOPICS)):
        source = args.paper if item == "attention" else root / f"{item}.pdf"
        prompts = root / f"{item}-probe.json"
        prompts.write_text(json.dumps([{"term": term, "page": i + 1} for i, term in enumerate(terms)]))
        for mode in ("plain", "vision"):
            out = root / f"{item}-{mode}.json"
            try:
                cost = run([swift, source, mode, prompts], out.with_suffix(".err"), out)
                metrics = json.loads(out.read_text().splitlines()[-1])
                rows.append(dict(case=item, engine=mode, **metrics, **cost))
            except subprocess.CalledProcessError as exc:
                rows.append(dict(case=item, engine=mode, error=exc.returncode))
    report = {"sha256": PAPER, "tesseract": subprocess.check_output(
        [tesseract, "--version"], text=True).splitlines()[0], "cases": rows}
    (root / "out.json").write_text(json.dumps(report, indent=2) + "\n")
    for label in ["vision", "tesseract"]:
        subset = [x for x in rows if x["case"] == "image" and x["engine"] == label and x["trial"] == 1]
        print(label, {key: [sum(r[key][j] for r in subset) for j in range(2)] for key in ("words", "values", "units")})
    for row in rows:
        if row["case"] == "image":
            continue
        print(row["case"], row["engine"], row.get("error", "-"),
              {k: sum(r[k] for r in row.get("results", [])) for k in ("found", "exact", "rightPage", "fromOCR")})


if __name__ == "__main__":
    main()
