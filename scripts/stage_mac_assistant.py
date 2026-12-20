"""Bundle the offline Mac assistant from pinned model and llama.cpp release assets."""
import hashlib
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

QWEN = "Qwen3-0.6B-Q4_K_M.gguf"
WEIGHTS = "ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a"
REVISION = "50968a4468ef4233ed78cd7c3de230dd1d61a56b"
MAC_RUNTIMES = {
    "arm64": ("llama-b11669-bin-macos-arm64.tar.gz", "dbed55493d72bc1ba2babc8770d669c2289b5bc4ee9fb2a4dfc158d45b7d13fd"),
    "x86_64": ("llama-b11669-bin-macos-x64.tar.gz", "cab28238d78158109b48deb27b05d50e0dcef56275d2e76da9ca8281526c7532"),
}
LICENCES = Path(__file__).resolve().parents[1] / "docs/model-licences"


def verify(file, digest):
    h = hashlib.sha256()
    with file.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    if h.hexdigest() != digest:
        raise ValueError(f"Checksum mismatch: {file.name}")


def asset(cache, name, url, digest):
    dest = cache / name
    if not dest.is_file():
        with tempfile.TemporaryDirectory(dir=cache) as stage:
            part = Path(stage) / name
            subprocess.run(["/usr/bin/curl", "--proto", "=https", "--proto-redir", "=https",
                            "--fail", "--location", "--silent", "--show-error", "--connect-timeout",
                            "20", "--max-time", "900", "--retry", "2", "-o", str(part), url], check=True)
            verify(part, digest)
            os.replace(part, dest)
    else:
        verify(dest, digest)
    return dest


def stage_whisper(cache, package, architecture):
    name = "ggml-base.en-q5_1.bin"
    model = asset(cache, name, "https://huggingface.co/ggerganov/whisper.cpp/resolve/"
                  "5359861c739e955e79d9a303bcbc70fb988958b1/" + name,
                  "4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f")
    archive = asset(cache, "whisper.cpp-1.8.6.tar.gz",
                    "https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v1.8.6",
                    "f8e632016ceae556f3132a16c7f704be1e7715595041f474fa81a2b64c1abf7c")
    built = cache / f"whisper-cli-1.8.6-{architecture}-portable-cpu"
    if not built.is_file():
        cmake = [shutil.which("cmake")] if shutil.which("cmake") else ["uv", "tool", "run", "--from", "cmake==3.31.6", "cmake"]
        with tempfile.TemporaryDirectory(dir=cache) as scratch:
            target = Path(scratch) / "build"
            # Archive bytes are pinned to this upstream release above.
            subprocess.run(["/usr/bin/tar", "-xzf", str(archive), "-C", scratch], check=True)
            # Keep build-machine paths out of __FILE__ and compiled diagnostics.
            remap = f'-ffile-prefix-map="{scratch}"=/whisper-source'
            subprocess.run(cmake + ["-S", str(Path(scratch) / "whisper.cpp-1.8.6"), "-B", str(target),
                f"-DCMAKE_OSX_ARCHITECTURES={architecture}", "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_DEPLOYMENT_TARGET=15.0", "-DBUILD_SHARED_LIBS=OFF",
                f"-DCMAKE_C_FLAGS={remap}", f"-DCMAKE_CXX_FLAGS={remap}",
                "-DGGML_NATIVE=OFF", "-DGGML_OPENMP=OFF", "-DGGML_METAL=OFF", "-DWHISPER_BUILD_TESTS=OFF",
                "-DWHISPER_BUILD_SERVER=OFF"], check=True)
            subprocess.run(cmake + ["--build", str(target), "--target", "whisper-cli", "--parallel", "4"], check=True)
            binary = target / "bin/whisper-cli"
            subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(binary)], check=True)
            os.replace(binary, built)
    shutil.copy2(built, package / "runtime/whisper-cli")
    shutil.copyfile(model, package / name)
    with tarfile.open(archive) as tar:
        with tar.extractfile("whisper.cpp-1.8.6/LICENSE") as src, (package / "whisper.cpp-MIT.txt").open("wb") as out:
            shutil.copyfileobj(src, out)
    shutil.copyfile(LICENCES / "Whisper-MIT.txt", package / "Whisper-MIT.txt")
    gate = "ggml-silero-v5.1.2.bin"
    detector = asset(cache, gate, "https://huggingface.co/ggml-org/whisper-vad/resolve/"
                     "9ffd54a1e1ee413ddf265af9913beaf518d1639b/" + gate,
                     "29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf")
    shutil.copyfile(detector, package / gate)
    shutil.copyfile(LICENCES / "Silero-MIT.txt", package / "Silero-MIT.txt")


def stage_sentence_model(cache, package):
    revision = "c683f20435a63c9884472f5de9f56865e865fd99"
    base = f"https://huggingface.co/haihengh/all-MiniLM-L6-v2-coreml/resolve/{revision}/"
    model = "all-minilm-l6-v2.mlpackage"
    members = {
        "Manifest.json": "550e4c51f2dcb47dfd58d2249663c379dc4ceb633be6cc7355fe4f56f369cec7",
        "Data/com.apple.CoreML/model.mlmodel": "6201aeebdc5d31966147fc286890a7c4eb9cff31bce925b683dc5a6ac62497c7",
        "Data/com.apple.CoreML/weights/weight.bin": "84cbd97f75e18368c9ba9566bb51614f8f7d56f659c171124bf4447cc2145bde",
    }
    with tempfile.TemporaryDirectory() as scratch:
        source = Path(scratch) / model
        for name, digest in members.items():
            target = source / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(asset(cache, f"minilm-{digest}", base + model + "/" + name, digest), target)
        compile_model = (
            "import CoreML; let fm = FileManager.default; "
            "let model = try MLModel.compileModel(at: URL(fileURLWithPath: CommandLine.arguments[1])); "
            "defer { try? fm.removeItem(at: model) }; "
            "try fm.copyItem(at: model, to: URL(fileURLWithPath: CommandLine.arguments[2]))"
        )
        subprocess.run(["xcrun", "swift", "-e", compile_model, str(source), str(package / "MiniLM.mlmodelc")], check=True)
    vocab = asset(cache, "minilm-vocab.txt", base + "tokenizer/vocab.txt",
                  "07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3")
    shutil.copyfile(vocab, package / "minilm-vocab.txt")
    shutil.copyfile(LICENCES / "Qwen-Apache-2.0.txt", package / "MiniLM-Apache-2.0.txt")


def stage(resources):
    architecture = os.environ.get("AETHER_MAC_ARCH", platform.machine())
    archive_name, runtime_digest = MAC_RUNTIMES[architecture]
    cache = Path.home() / "Library/Caches/AetherOmni/assistant-build"
    cache.mkdir(parents=True, exist_ok=True)
    local = asset(cache, QWEN, f"https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/{REVISION}/{QWEN}", WEIGHTS)
    archive = asset(cache, archive_name, f"https://github.com/ggml-org/llama.cpp/releases/download/b11669/{archive_name}", runtime_digest)

    with tempfile.TemporaryDirectory(dir=resources) as scratch:
        package = Path(scratch) / "LocalAssistant"
        runtime = package / "runtime"
        runtime.mkdir(parents=True)
        shutil.copyfile(local, package / QWEN)
        for file in ("Qwen-Apache-2.0.txt", "llama.cpp-MIT.txt"):
            shutil.copyfile(LICENCES / file, package / file)
        with tarfile.open(archive, "r:gz") as tar:
            for entry in tar:
                path = Path(entry.name)
                if path.parent != Path("llama-b11669"):
                    continue
                if path.name != "llama-completion" and not (
                    path.name.startswith(("libggml", "libllama.", "libllama-common.", "libllama-completion-impl."))
                    and path.suffix == ".dylib"
                ):
                    continue
                dest = runtime / path.name
                if entry.issym() and Path(entry.linkname).name == entry.linkname:
                    dest.symlink_to(entry.linkname)
                elif entry.isfile():
                    with tar.extractfile(entry) as src, dest.open("xb") as out:
                        shutil.copyfileobj(src, out)
                    dest.chmod(0o755)
                    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(dest)],
                                   stderr=subprocess.DEVNULL, check=True)
                else:
                    raise ValueError(f"Invalid runtime member: {entry.name}")
        assert (runtime / "llama-completion").is_file()
        assert all(path.resolve(strict=True).parent == runtime.resolve() for path in runtime.iterdir())
        (package / "NOTICES.txt").write_text(
            f"Qwen3 0.6B Q4_K_M by Qwen, quantization by Unsloth, Apache-2.0.\n"
            f"https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/tree/{REVISION}\n"
            "llama.cpp b11669 by llama.cpp contributors, MIT.\n"
            "https://github.com/ggml-org/llama.cpp/releases/tag/b11669\n")
        stage_whisper(cache, package, architecture)
        stage_sentence_model(cache, package)
        with (package / "NOTICES.txt").open("a") as notices:
            notices.write("Speech activity detection: Silero VAD v5.1.2 by the Silero Team, MIT.\n"
                          "https://github.com/snakers4/silero-vad\n"
                          "GGML conversion: https://huggingface.co/ggml-org/whisper-vad/tree/9ffd54a1e1ee413ddf265af9913beaf518d1639b\n")
            notices.write("Sentence model: sentence-transformers/all-MiniLM-L6-v2, Apache-2.0.\n"
                          "Core ML conversion: https://huggingface.co/haihengh/all-MiniLM-L6-v2-coreml/tree/c683f20435a63c9884472f5de9f56865e865fd99\n")
            notices.write("Speech recognition: whisper.cpp v1.8.6 by Georgi Gerganov and contributors, MIT.\n"
                          "OpenAI Whisper base.en weights (q5_1 conversion), MIT.\n"
                          "https://github.com/ggml-org/whisper.cpp/releases/tag/v1.8.6\n"
                          "https://huggingface.co/ggerganov/whisper.cpp/tree/5359861c739e955e79d9a303bcbc70fb988958b1\n")
        package.rename(resources / package.name)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
