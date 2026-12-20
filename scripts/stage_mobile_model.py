"""Prepare only the pinned, Apache-licensed sentence model for Aether on iOS."""
from pathlib import Path
from tempfile import TemporaryDirectory
from stage_mac_assistant import stage_sentence_model

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "apps/apple/Companion/TopicModel"


def stage():
    cache = Path.home() / "Library/Caches/AetherOmni/assistant-build"
    cache.mkdir(parents=True, exist_ok=True)
    if not (OUTPUT / "NOTICE.txt").is_file() or OUTPUT.is_symlink():
        raise ValueError("Missing the source-controlled model notice")
    with TemporaryDirectory(dir=OUTPUT.parent, prefix=".prepare-") as scratch:
        staging = Path(scratch)
        stage_sentence_model(cache, staging)  # Verifies all four downloads, including cached files.
        names = ["MiniLM-Apache-2.0.txt", "minilm-vocab.txt", "MiniLM.mlmodelc"]
        if not (staging / names[-1]).is_dir() or any(not (staging / n).is_file() for n in names[:-1]):
            raise ValueError("Model staging is incomplete")
        # Only replace generated files. Undo an incomplete installation on failure.
        replaced, installed = [], []
        try:
            for name in names:
                dest = OUTPUT / name
                if dest.is_symlink():
                    raise ValueError(f"Unexpected symbolic link at {name}")
                if dest.exists():
                    dest.rename(staging / ("old-" + name))
                    replaced.append(name)
                (staging / name).rename(dest)
                installed.append(name)
        except BaseException:
            for name in reversed(installed):
                (OUTPUT / name).rename(staging / name)
            for name in reversed(replaced):
                (staging / ("old-" + name)).rename(OUTPUT / name)
            raise
    print("MiniLM is ready for the iPhone and iPad target.")


if __name__ == "__main__":
    stage()
