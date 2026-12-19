"""Whisper/Silero trial with Aether's shipping process flags. Use a private working directory."""
import argparse
from array import array
import hashlib
import json
from pathlib import Path
import re
import statistics
import wave

import jiwer
from measure import run


def tokens(line):
    # Keep contractions and numerals. No synonym, spelling or quantity substitutions.
    text = line.lower().replace("’", "'")
    return re.findall(r"[a-z0-9]+(?:['.][a-z0-9]+)*", text)


def evaluate(item, segments):
    reference, ref_start = [], []
    for start, end, text in item["cues"]:
        words = tokens(text)
        reference.extend(words)
        ref_start.extend([start] * len(words))
    observed, boundaries = [], {}
    invalid = 0
    previous = -1
    for part in segments:
        text = part["text"].strip()
        if text in ("[BLANK_AUDIO]", "[MUSIC]", "[SILENCE]", "(silence)", ""):
            continue
        start = part["offsets"]["from"]
        if start < 0 or start < previous or start >= item["ms"]:
            invalid += 1
        previous = start
        boundaries[len(observed)] = start
        observed.extend(tokens(text))
    stats = jiwer.process_words(" ".join(reference), " ".join(observed))
    delta = []
    # Compare each correctly aligned first word to the start of its *caption*.
    # Cue bounds are coarse and LibriSpeech references span an entire utterance.
    for match in stats.alignments[0]:
        if match.type != "equal":
            continue
        for k in range(match.hyp_start_idx, match.hyp_end_idx):
            if k in boundaries:
                delta.append(abs(boundaries[k] - ref_start[match.ref_start_idx + k - match.hyp_start_idx]))
    return dict(words=len(reference), heard=len(observed), ins=stats.insertions, sub=stats.substitutions,
                deleted=stats.deletions, errors=stats.insertions + stats.deletions + stats.substitutions,
                exact=int(reference == observed), nstarts=len(boundaries), invalid=invalid, delta=delta)


def trial():
    ap = argparse.ArgumentParser()
    for name in ["corpus", "cli", "base", "output"]:
        ap.add_argument("--" + name, type=Path, required=True)
    ap.add_argument("--turbo", type=Path)
    ap.add_argument("--variants", nargs="+", default=["base", "vad5", "vad6", "turbo"])
    ap.add_argument("--repeats", type=int, default=1)
    ap.add_argument("--clips", nargs="+")
    options = ap.parse_args()
    corpus = options.corpus
    manifest = json.loads((corpus / "manifest.json").read_text())
    output = options.output
    output.mkdir(parents=True, exist_ok=True)
    for name, expected in [(options.base, "4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f"),
                           (options.turbo, "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"),
                           (corpus / "ggml-silero-v5.1.2.bin", "29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf"),
                           (corpus / "ggml-silero-v6.2.0.bin", "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987")]:
        if name:
            with name.open("rb") as handle:
                if hashlib.file_digest(handle, "sha256").hexdigest() != expected:
                    raise ValueError("Check " + name.name)
    variants = options.variants
    rows = []
    for it in range(options.repeats):
        for i, key in enumerate(options.clips or manifest):
            item = manifest[key]
            audio = corpus / (key + ".wav")
            with wave.open(str(audio), "rb") as sound:
                pcm = sound.readframes(sound.getnframes())
                assert hashlib.sha256(pcm).hexdigest() == item["sha"]
                audible = sum(abs(x) > 65 for x in array("h", pcm)) >= 80
            j = (it + i) % len(variants)
            for version in variants[j:] + variants[:j]:
                base = output / f"{key}-{version}-{it}"
                metrics = Path(str(base) + ".metrics")
                if not metrics.exists():
                    segments = []
                    measured = dict(wall=0, cpu=0, rss=0)
                    if audible:
                        model = options.turbo if version == "turbo" else options.base
                        assert model and model.is_file()
                        cmd = [options.cli, "-m", model, "-f", audio, "-of", base, "-oj", "-ng", "-l", "en", "-t", "2"]
                        vad = {"vad5": "5.1.2", "vad6": "6.2.0"}.get(version)
                        if vad:
                            cmd.extend(["--vad", "-vm", corpus / f"ggml-silero-v{vad}.bin"])
                        elif version == "greedy":
                            cmd.extend(["-bs", "1", "-bo", "1"])
                        elif version not in ("base", "turbo"):
                            raise ValueError(version)
                        path = Path(str(base) + ".json")
                        path.unlink(missing_ok=True)
                        measured = run(cmd, str(base) + ".log", timeout=420)
                        segments = json.loads(path.read_text(encoding="utf-8"))["transcription"]
                    score = evaluate(item, segments)
                    metrics.write_text(json.dumps(dict(clip=key, ms=item["ms"], variant=version,
                                                       repeat=it, **measured, **score)))
                rows.append(json.loads(metrics.read_text()))
            print(key, flush=True)
    (output / "speech-results.json").write_text(json.dumps(rows, indent=2))
    for mode in variants:
        for kind in ("physics", "reading", "taps", "pause"):
            samples = [r for r in rows if r["variant"] == mode and r["clip"].startswith(kind)]
            if not samples:
                continue
            words = sum(r["words"] for r in samples)
            errors = sum(r["errors"] for r in samples)
            dt = [v for r in samples for v in r["delta"]]
            print(mode, kind, "samples", len(samples), "errors/words", errors, words,
                  "WER", round(errors * 100 / words, 3) if words else None,
                  "wall", round(sum(r["wall"] for r in samples), 2),
                  "cpu", round(sum(r["cpu"] for r in samples), 2),
                  "RSS", max(r["rss"] for r in samples),
                  "delta(ms)", statistics.median(dt) if dt else None, len(dt))


if __name__ == "__main__":
    trial()
