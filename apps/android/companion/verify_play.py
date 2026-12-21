"""Check both upload bundles together using the official bundletool and JDK 17."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
from xml.etree import ElementTree
from zipfile import ZipFile

from stage_topics import ASSETS
from verify_apk import APPLICATION, CERTIFICATE, VERSION, VERSION_CODES, aligned, require

TOOL_SHA256 = "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29"
A = "{http://schemas.android.com/apk/res/android}"


def command(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)


def signature(path):
    # jarsigner normally exits zero even if an input was never signed. Check its
    # result and match the actual certificate against the expected upload key.
    lang = "-J-Duser.language=en"
    result = command("jarsigner", lang, "-verify", path)
    require("jar verified." in result and "unsigned entries" not in result.lower(),
            f"{path.name}: incomplete signature")
    info = command("keytool", lang, "-printcert", "-jarfile", path)
    prints = re.findall(r"SHA256:\s*([A-F0-9:]{95})", info)
    require([s.replace(":", "").lower() for s in prints] == [CERTIFICATE],
            f"{path.name}: wrong signing certificate")


def check(tool, path, variant, signed):
    watch = variant == "wear"
    if signed:
        signature(path)

    def bundle(*args):
        return command("java", "-jar", tool, *args, f"--bundle={path}")

    bundle("validate")
    manifest = ElementTree.fromstring(bundle("dump", "manifest"))
    require(manifest.get("package") == APPLICATION, "Mismatched package")
    require(manifest.get(A + "versionName") == VERSION, "Mismatched version")
    require(manifest.get(A + "versionCode") == str(VERSION_CODES[variant]), "Wrong version code")
    sdk = manifest.find("uses-sdk")
    require(sdk.get(A + "minSdkVersion") == ("30" if watch else "26"), "Unexpected minimum SDK")
    require(sdk.get(A + "targetSdkVersion") == "37", "Unexpected target SDK")
    app = manifest.find("application")
    for flag in ("debuggable", "testOnly", "usesCleartextTraffic", "allowBackup"):
        default = "true" if flag in ("allowBackup", "usesCleartextTraffic") else "false"
        require(app.get(A + flag, default) == "false", f"Check {flag}")
    permissions = {el.get(A + "name") for el in manifest if el.tag.startswith("uses-permission")}
    allowed = {APPLICATION + ".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"}
    features = {el.get(A + "name"): el.get(A + "required", "true")
                for el in manifest.findall("uses-feature")}
    hardware = "android.hardware.type.watch"
    if watch:
        require(features.get(hardware) == "true", "Watch hardware requirement missing")
        metadata = {el.get(A + "name"): el.get(A + "value") for el in app.findall("meta-data")}
        require(metadata.get("com.google.android.wearable.standalone") == "true", "Watch no longer standalone")
    else:
        allowed.add("android.permission.CAMERA")
        require(hardware not in features, "Unexpected watch feature")
        for suffix in ("", ".any", ".autofocus"):
            require(features.get("android.hardware.camera" + suffix) == "false", "Camera must be optional")
    require(permissions == allowed, f"Review new manifest permissions: {permissions ^ allowed}")
    config = json.loads(bundle("dump", "config"))
    native = config["optimizations"]["uncompressNativeLibraries"]
    require(native.get("alignment") == "PAGE_ALIGNMENT_16K", "Check native page alignment")
    with ZipFile(path) as archive:
        entries = archive.namelist()
        require(archive.testzip() is None and len(entries) == len(set(entries)), "Corrupt bundle")
        require("BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map" in entries, "Missing R8 map")
        require(not any(e.endswith((".p12", ".jks", ".keystore")) or "/assets/study-" in e for e in entries),
                "Check private or test files")
        libraries = [e for e in entries if e.startswith("base/lib/") and e.endswith(".so")]
        platforms = {"arm64-v8a", "armeabi-v7a", "x86", "x86_64"} if watch else {"arm64-v8a"}
        require({e.split("/")[2] for e in libraries} == platforms, "Incorrect ABI coverage")
        for e in libraries:
            if e.split("/")[2] in {"arm64-v8a", "x86_64"}:
                aligned(archive.read(e), e)
        prefix = "base/assets/topics/"
        if watch:
            require(not any(e.startswith(prefix) or "onnxruntime" in e for e in entries), "Model on watch")
        else:
            for filename, _, digest in ASSETS:
                require(hashlib.sha256(archive.read(prefix + filename)).hexdigest() == digest, filename)
            for name in ("MiniLM-Apache-2.0.txt", "NOTICE.txt", "ONNX-LICENSE.txt", "ONNX-ThirdPartyNotices.txt"):
                require(archive.read(prefix + name), "Missing " + name)
    print(f"{variant} {VERSION} ({VERSION_CODES[variant]}) passed. Upload signature checked: {signed}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundletool", type=Path, help="bundletool-all-1.18.3.jar")
    parser.add_argument("phone", type=Path)
    parser.add_argument("wear", type=Path)
    parser.add_argument("--signed", action="store_true", help="Require complete signatures and the Aether certificate")
    args = parser.parse_args()
    require(hashlib.sha256(args.bundletool.read_bytes()).hexdigest() == TOOL_SHA256, "Wrong bundletool digest")
    require(VERSION_CODES["phone"] != VERSION_CODES["wear"], "Play version codes must be unique")
    for name in ("phone", "wear"):
        check(args.bundletool, getattr(args, name), name, args.signed)
