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

QWEN = "qwen2.5-0.5b-instruct-q4_0.gguf"
WEIGHTS = "7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed"
REVISION = "9217f5db79a29953eb74d5343926648285ec7e67"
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
    name = "ggml-tiny.en-q5_1.bin"
    model = asset(cache, name, "https://huggingface.co/ggerganov/whisper.cpp/resolve/"
                  "5359861c739e955e79d9a303bcbc70fb988958b1/" + name,
                  "c77c5766f1cef09b6b7d47f21b546cbddd4157886b3b5d6d4f709e91e66c7c2b")
    archive = asset(cache, "whisper.cpp-1.8.6.tar.gz",
                    "https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v1.8.6",
                    "f8e632016ceae556f3132a16c7f704be1e7715595041f474fa81a2b64c1abf7c")
    built = cache / f"whisper-cli-1.8.6-{architecture}-cpu"
    if not built.is_file():
        cmake = [shutil.which("cmake")] if shutil.which("cmake") else ["uv", "tool", "run", "--from", "cmake==3.31.6", "cmake"]
        with tempfile.TemporaryDirectory(dir=cache) as scratch:
            target = Path(scratch) / "build"
            # Archive bytes are pinned to this upstream release above.
            subprocess.run(["/usr/bin/tar", "-xzf", str(archive), "-C", scratch], check=True)
            subprocess.run(cmake + ["-S", str(Path(scratch) / "whisper.cpp-1.8.6"), "-B", str(target),
                f"-DCMAKE_OSX_ARCHITECTURES={architecture}", "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_DEPLOYMENT_TARGET=15.0", "-DBUILD_SHARED_LIBS=OFF",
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


def stage(resources):
    architecture = os.environ.get("AETHER_MAC_ARCH", platform.machine())
    archive_name, runtime_digest = MAC_RUNTIMES[architecture]
    cache = Path.home() / "Library/Caches/AetherOmni/assistant-build"
    cache.mkdir(parents=True, exist_ok=True)
    local = Path("/Applications/Velin Offline Preview.app/Contents/Resources/LocalAssistant") / QWEN
    if local.is_file():
        verify(local, WEIGHTS)
    else:
        local = asset(cache, QWEN, f"https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/{REVISION}/{QWEN}", WEIGHTS)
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
                    path.name.startswith(("libggml", "libllama", "libmtmd")) and path.suffix == ".dylib"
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
            f"Qwen2.5 0.5B Instruct Q4_0 by Qwen, Apache-2.0.\n"
            f"https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/tree/{REVISION}\n"
            "llama.cpp b11669 by llama.cpp contributors, MIT.\n"
            "https://github.com/ggml-org/llama.cpp/releases/tag/b11669\n")
        stage_whisper(cache, package, architecture)
        with (package / "NOTICES.txt").open("a") as notices:
            notices.write("Speech recognition: whisper.cpp v1.8.6 by Georgi Gerganov and contributors, MIT.\n"
                          "OpenAI Whisper tiny.en weights (q5_1 conversion), MIT.\n"
                          "https://github.com/ggml-org/whisper.cpp/releases/tag/v1.8.6\n"
                          "https://huggingface.co/ggerganov/whisper.cpp/tree/5359861c739e955e79d9a303bcbc70fb988958b1\n")
        package.rename(resources / package.name)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
