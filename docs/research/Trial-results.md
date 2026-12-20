# What Aether tested

This page describes the archived source trials attached to revision `e58cdba` and local changes. It repairs the results link in the project README. Read the [100 candidates](candidates.json), [measurements](measurements.json), [selection](../../tests/trials/selection.json) and [test code](../../tests/trials) for the full inputs. These are historical results. The new [motion comparison](../Studio-motion.md) has separate tests.

## How to read the results

There are 18 note and retrieval entries, 16 audio, 18 document, 18 performance, 14 task and 16 interface entries. Fifteen reached the trial list. Some were compared as design patterns or as the existing local implementation. **Keep** covers the tested use only. For example, the LlamaIndex entry retains a citation practice in Swift. It does not require a Python service in the notebook.

| Trial | Project | Evaluated use | Decision | Evidence or implementation |
|---|---|---|---|---|
| 1 | [apple/swift-algorithms](https://github.com/apple/swift-algorithms) | Bounded selection | Defer | [`RankedPrefix.swift`](../../apps/apple/Demo/RankedPrefix.swift) |
| 2 | [snakers4/silero-vad](https://github.com/snakers4/silero-vad) | Two pinned GGML versions | Keep | [`LectureCapture.swift`](../../apps/apple/Demo/LectureCapture.swift) |
| 3 | [huggingface/sentence-transformers](https://github.com/huggingface/sentence-transformers) | Existing MiniLM · Core ML | Keep | [`SemanticNotebook.swift`](../../apps/apple/Demo/SemanticNotebook.swift) |
| 4 | [helix-editor/nucleo](https://github.com/helix-editor/nucleo) | Existing native matcher | Defer | [`retrieval.rs`](../../tests/trials/retrieval.rs) |
| 5 | [kivikakk/comrak](https://github.com/kivikakk/comrak) | Native task extraction | Keep | [`src`](../../core/aether-core/src) |
| 6 | [run-llama/llama_index](https://github.com/run-llama/llama_index) | Native citation design | Keep | [`StudyEvidence.swift`](../../apps/apple/Demo/StudyEvidence.swift) |
| 7 | [BurntSushi/jiff](https://github.com/BurntSushi/jiff) | Civil calendar dates | Keep | [`src`](../../core/aether-core/src) |
| 8 | [rusqlite/rusqlite](https://github.com/rusqlite/rusqlite) | Existing local FTS5 index | Keep | [`src`](../../core/aether-core/src) |
| 9 | [xhluca/bm25s](https://github.com/xhluca/bm25s) | Isolated lexical ranker | Discard | [`study.py`](../../tests/trials/study.py) |
| 10 | [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | Existing runtime · two GGUF models | Keep | [`StudyClaimCheck.swift`](../../apps/apple/Demo/StudyClaimCheck.swift) |
| 11 | [ggml-org/whisper.cpp](https://github.com/ggml-org/whisper.cpp) | Bundled engine · two models and a decoding change | Keep | [`stage_mac_assistant.py`](../../scripts/stage_mac_assistant.py) |
| 12 | [steveruizok/perfect-freehand](https://github.com/steveruizok/perfect-freehand) | Isolated vector pen | Defer | [`replay.py`](../../tests/trials/replay.py) |
| 13 | [iyulab/unpdf](https://github.com/iyulab/unpdf) | Page-aware import | Keep | [`Documents.swift`](../../tests/trials/Documents.swift) |
| 14 | [google/ink-stroke-modeler](https://github.com/google/ink-stroke-modeler) | Isolated C++ pen | Discard | [`replay.py`](../../tests/trials/replay.py) |
| 15 | [tesseract-ocr/tesseract](https://github.com/tesseract-ocr/tesseract) | Isolated OCR engine | Discard | [`papers.py`](../../tests/trials/papers.py) |

## What changed in these trials

- **Different wording.** In the recorded second candidate set, a meaning-based match ranked the expected page first on 12 of 16 paraphrases. Literal search found it first on 1 of 16 and the isolated lexical ranker on 7 of 16. All three reached 16 of 16 for keyword prompts. A related page may still lack the requested fact. In the semantic trial all eight such cases were ineligible for generated answers. Check the passage before using it.
- **Local answers.** Of 12 cases per model, 8 current and 11 alternative answers passed the literal test. The claim guard accepted 8 and 12 respectively. This disagreement is a reason to keep exact excerpts available. The sample cannot establish error-free generation.
- **Transcription.** On the Mac holdout, 71 errors across 1,472 reference words gave a 4.82% word error rate. With the recorded VAD5 configuration, 61 errors gave 4.14%. The Windows record covers a different split of 3,061 words. Its counts were 114 and 101 errors, or 3.72% and 3.30%. The totals cover selected recordings, not all accents or lecture halls. Check vocabulary, negatives, numbers and units against audio.
- **Local search.** On the 3,000-page Mac run the recorded common query changed from 14.24 to 12.39 ms and quick lookup from 3.85 to 3.27 ms. On Windows the common query improved from 15.40 to 12.19 ms while the quick lookup slowed from 3.12 to 4.38 ms. A flat sub-10-ms promise would misrepresent both machines.
- **Source integrity.** The four input file hashes stored under `inputs` in the measurements file matched this checkout during the Studio review. Page-level OCR data and pen traces remain separate under `papers` and `prior.ink`. The latter records replayed geometries and timings. Measure pen-to-pixel latency on hardware.

## Recheck the input files

```sh
python3 - <<'PY'
import hashlib, json, pathlib
record = json.loads(pathlib.Path("docs/research/measurements.json").read_text())
for name, digest in record["inputs"].items():
    if hashlib.sha256(pathlib.Path(name).read_bytes()).hexdigest() != digest:
        raise SystemExit("Changed since the trial: " + name)
print("All saved inputs match")
PY
```

The recorded RSS figures describe individual processes. Summing their separate peaks would give an incorrect total memory measurement.
