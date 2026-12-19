"""Optional Windows x64 CPU evaluation. Prints scores only. Never accepts personal files."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

import imageio_ffmpeg

from speech_corpus import build, download

HERE = Path(__file__).resolve().parent


def prepare(temp):
    package = temp / "whisper.tar.gz"
    download("https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v1.8.6", package,
             "f8e632016ceae556f3132a16c7f704be1e7715595041f474fa81a2b64c1abf7c")
    with tarfile.open(package, "r:gz") as archive:
        archive.extractall(temp, filter="data")
    directory = temp / "compile"
    subprocess.run(["cmake", "-S", temp/"whisper.cpp-1.8.6", "-B", directory,
                    "-A", "x64", "-DBUILD_SHARED_LIBS=OFF", "-DGGML_NATIVE=OFF",
                    "-DGGML_OPENMP=OFF", "-DGGML_METAL=OFF", "-DWHISPER_BUILD_TESTS=OFF",
                    "-DWHISPER_BUILD_SERVER=OFF"], check=True)
    subprocess.run(["cmake", "--build", directory, "--config", "Release",
                    "--target", "whisper-cli", "--parallel", "3"], check=True)
    return next(directory.rglob("whisper-cli.exe"))


def main():
    if os.name != "nt":
        raise SystemExit("Use speech_trial.py with the shipped binary on a Mac.")
    os.environ["AETHER_FFMPEG"] = imageio_ffmpeg.get_ffmpeg_exe()
    os.environ["PYTHONUTF8"] = "1"
    with tempfile.TemporaryDirectory() as scratch:
        temp = Path(scratch)
        cli = prepare(temp)
        model = temp / "ggml-base.en-q5_1.bin"
        download("https://huggingface.co/ggerganov/whisper.cpp/resolve/"
                 "5359861c739e955e79d9a303bcbc70fb988958b1/" + model.name, model,
                 "4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f")
        for name, holdout in [("first", False), ("second", True)]:
            corpus = temp / name
            report = temp / ("metrics-" + name)
            # If the dataset service is unavailable, keep the pinned mechanics
            # clips and mark the exclusion. Never count missing readings as correct.
            try:
                build(corpus, holdout)
            except Exception as exc:
                print("Full corpus unavailable:", type(exc).__name__, "retrying mechanics only.")
                build(corpus, holdout, physics_only=True)
            subprocess.run([sys.executable, HERE / "speech_trial.py", "--cli", cli, "--base", model,
                            "--corpus", corpus, "--output", report, "--variants", "base", "vad5"], check=True)
            scores = json.loads((report / "speech-results.json").read_bytes())
            records = json.loads((corpus / "manifest.json").read_bytes())
            for item in scores:
                item["sha"] = records[item["clip"]]["sha"]
                print("AETHER_VOICE=" + json.dumps(item, separators=(",", ":")))


if __name__ == "__main__":
    main()
