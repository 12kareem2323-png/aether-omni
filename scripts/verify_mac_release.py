#!/usr/bin/env python3
"""Sign a staged Aether bundle or check a downloaded release without changing it."""
import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess as sp
import sys

from stage_mac_assistant import QWEN, WEIGHTS, verify


def require(ok, message):
    if not ok:
        raise ValueError(message)


def output(*args):
    return sp.check_output(args, encoding="utf-8", stderr=sp.STDOUT)


def version(raw):
    return tuple((list(map(int, raw.split("."))) + [0, 0])[:3])


def inside(path, directory):
    try:
        path.resolve(strict=True).relative_to(directory)
    except (ValueError, OSError, RuntimeError) as exc:
        raise ValueError(f"Missing or external bundle member: {path.name}") from exc


def binary(file, arch, minimum, content, runtime):
    require(output("lipo", "-archs", file).strip().split() == [arch],
            f"Invalid architecture for {file.name}")
    load = output("otool", "-l", file)
    target = re.search(r"\bminos\s+([0-9.]+)|LC_VERSION_MIN_MACOSX\s+cmdsize\s+\d+\s+version\s+([0-9.]+)", load)
    require(target and version(target.group(1) or target.group(2)) <= minimum,
            f"Minimum macOS version is missing or too high in {file.name}")
    for path in re.findall(r"\bcmd LC_RPATH\s+cmdsize \d+\s+path (.+?) \(offset", load):
        require(path.startswith(("/System/Library/", "/usr/lib/", "@loader_path", "@executable_path")),
                f"Nonportable run path in {file.name}")
    for line in output("otool", "-L", file).splitlines()[1:]:
        dep = line.strip().split(" (compatibility version", 1)[0]
        if dep.startswith(("/usr/lib/", "/System/Library/")):
            continue
        if dep.startswith("@rpath/"):
            base = runtime if file.parent == runtime else content / "Frameworks"
        elif dep.startswith(("@loader_path/", "@executable_path/")):
            base = file.parent
        else:
            raise ValueError(f"Nonportable dependency in {file.name}")
        location = base / dep.split("/", 1)[1]
        inside(location, content)
        require(location.is_file(), f"Invalid dependency in {file.name}")
    require(os.fsencode(str(Path.home()) + "/") not in file.read_bytes(),
            f"Builder home path present in {file.name}. Check path remapping.")


def run(options):
    app = options.bundle.resolve(strict=True)
    content = app / "Contents"
    require(app.suffix == ".app" and not content.is_symlink(), "Expected a staged .app directory.")
    for entry in content.rglob("*"):
        if entry.is_symlink():
            inside(entry, content)
        require(entry.name not in {".env", ".aether", ".git", ".DS_Store", "id_rsa", "id_ed25519"}
                and entry.suffix.lower() not in {".sqlite", ".db", ".key", ".p12", ".pem", ".mobileprovision"},
                f"Unwanted content in bundle: {entry.name}")
    info = plistlib.loads((content / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == "local.aetheromni.notes", "Unexpected bundle identifier")
    require(info["CFBundleVersion"].isdigit() and info["CFBundleShortVersionString"], "Missing version")
    minimum = version(info["LSMinimumSystemVersion"])
    require(minimum == (15, 0, 0), "Check the minimum macOS version and release notes")
    for key in ("NSMicrophoneUsageDescription", "NSRemindersFullAccessUsageDescription"):
        require(info.get(key), f"Missing privacy explanation: {key}")
    resources = content / "Resources"
    icon = resources / (info["CFBundleIconFile"] + ".icns")
    require(icon.read_bytes()[:4] == b"icns", "Missing Mac icon")
    if int(info["CFBundleVersion"]) >= 35:
        verify(resources / "aether-in-60-seconds.mp4", "8c702b1b9ebe414e1b62c25a16bc765471e7d8e1472ad081ef2ceba7f877c079")
        verify(resources / "aether-in-60-seconds.vtt", "d84f2d01b042685586cba03f99ed818de38d48764e28b730be1a05ac2ab8f740")
    if int(info["CFBundleVersion"]) >= 40:
        for name, digest in {
            "blue-hour.webp": "7472fe7b91971207940460942a396dea8ac70b1d7dbcc0729f31a1e3e781a03e",
            "ribbon.webp": "d993011981c23255d0fc6017bebba85a93dc630db1ec4e575e481b79310727ca",
            "moments.mp4": "d0615003cb137d964bbd5c950e5806ad6fd78b1db3e070b7bf39e130ab9f737d",
            "moments.vtt": "007aac9c6afd313bf92a163f3d0132b665e8d46492ea4bd8eb82205483166776",
        }.items():
            verify(resources / "studio" / name, digest)
    assistant = resources / "LocalAssistant"
    runtime = assistant / "runtime"
    if int(info["CFBundleVersion"]) >= 39:
        verify(assistant / "ggml-silero-v5.1.2.bin",
               "29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf")
        require((assistant / "Silero-MIT.txt").stat().st_size > 100, "Missing Silero notice")
    for file, sha in {
        QWEN: WEIGHTS,
        "ggml-base.en-q5_1.bin": "4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f",
        "MiniLM.mlmodelc/weights/weight.bin": "84cbd97f75e18368c9ba9566bb51614f8f7d56f659c171124bf4447cc2145bde",
        "minilm-vocab.txt": "07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3",
    }.items():
        verify(assistant / file, sha)
    for name in ["NOTICES", "MiniLM-Apache-2.0", "Qwen-Apache-2.0", "Whisper-MIT", "llama.cpp-MIT", "whisper.cpp-MIT"]:
        require((assistant / (name + ".txt")).stat().st_size > 100, f"Missing notice: {name}")
    require((resources / "Velin-LICENSE.txt").stat().st_size > 100, "Missing Velin licence")
    helper = content / "Helpers" / "Velin Linked Boards.app"
    helper_main = helper / "Contents/MacOS/VelinLinkedBoards"
    main = content / "MacOS" / info["CFBundleExecutable"]
    libraries = sorted(path for path in content.rglob("*.dylib") if not path.is_symlink())
    tools = [runtime / "llama-completion", runtime / "whisper-cli"]
    components = libraries + tools + [helper_main, main]
    for file in components:
        require(file.is_file() and not file.is_symlink() and os.access(file, os.X_OK),
                f"Missing executable: {file.name}")
        binary(file, options.arch, minimum, content, runtime)
    if options.finish:
        identity = os.environ.get("AETHER_SIGN_IDENTITY", "").strip() or "-"
        if identity != "-":
            require(identity.startswith("Developer ID Application: ") or re.fullmatch("[a-fA-F0-9]{40}", identity),
                    "Use a Developer ID Application identity or its certificate fingerprint")
            options.require_developer_id = True
        require(identity != "-" or not options.require_developer_id, "A Developer ID Application is required")
        flags = ["--options", "runtime", "--timestamp"] if identity != "-" else []
        # Inner files have already received ad hoc signatures in their build scripts.
        for component in (libraries + tools + [helper, app] if flags else [app]):
            sp.run(["/usr/bin/codesign", "--force", "--sign", identity, *flags, component], check=True)
    sp.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", app], check=True)
    for file in components:
        sp.run(["/usr/bin/codesign", "--verify", "--strict", file], check=True)
        if options.require_developer_id:
            signature = output("/usr/bin/codesign", "-dv", "--verbose=4", file)
            require("Authority=Developer ID Application:" in signature and "runtime" in signature
                    and "Timestamp=" in signature, f"Incomplete Developer ID signing on {file.name}")
    signature = output("/usr/bin/codesign", "-dv", "--verbose=4", app)
    status = "Developer ID" if "Authority=Developer ID Application:" in signature else "local signature"
    print(f"Aether Omni {info['CFBundleShortVersionString']} build {info['CFBundleVersion']} "
          f"({options.arch}, {status}). Verified {len(components)} native components and 3 model packages.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", choices=("arm64", "x86_64"), required=True)
    parser.add_argument("--finish", action="store_true", help="Sign the staging bundle before verification.")
    parser.add_argument("--require-developer-id", action="store_true")
    parser.add_argument("bundle", type=Path)
    try:
        run(parser.parse_args())
    except (OSError, ValueError, KeyError, sp.CalledProcessError) as error:
        print(f"Mac release check failed: {error}", file=sys.stderr)
        sys.exit(1)
