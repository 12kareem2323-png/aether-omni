"""Check actual release archives. Requires Android SDK Build Tools 37.0.0."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import struct
import subprocess
from zipfile import ZipFile, ZIP_STORED

from stage_topics import ASSETS

APPLICATION = "io.github.kareem2323.aetheromni"
VERSION = "0.12.1"
VERSION_CODES = {"phone": 4202, "lite": 4202, "wear": 4203}
CERTIFICATE = "7eae8171124ed2907564363e8df6df1988624b0d9b57b70711b0bfb69825df59"


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def run(tool, *args):
    root = Path(os.getenv("ANDROID_HOME") or os.environ["ANDROID_SDK_ROOT"])
    exe = root / "build-tools" / "37.0.0" / tool
    if os.name == "nt":
        exe = exe.with_suffix(".bat" if tool == "apksigner" else ".exe")
    return subprocess.check_output([str(exe), *args], text=True)


def aligned(data, name):
    """Check ELF load segments as well as the outer ZIP offsets for 16 KiB devices."""
    require(data.startswith(b"\x7fELF\x02\x01"), "Not a 64-bit little-endian library")
    offset, = struct.unpack_from("<Q", data, 32)
    size, count = struct.unpack_from("<HH", data, 54)
    loads = 0
    for segment in range(count):
        kind, _, filepos, addr, _, _, _, alignment = struct.unpack_from("<IIQQQQQQ", data, offset + segment * size)
        if kind == 1:
            loads += 1
            require(alignment >= 16384 and (filepos - addr) % 16384 == 0, "Check 16 KiB pages for " + name)
    require(loads > 0, "Missing ELF load segments")


def verify(variant, path, signed=False):
    watch = variant == "wear"
    topics = variant == "phone"
    if signed:
        signature = run("apksigner", "verify", "--print-certs", path)
        certs = re.findall(r"certificate SHA-256 digest: ([0-9a-f]{64})", signature)
        require(certs == [CERTIFICATE], "Unexpected signing certificate")
    run("zipalign", "-c", "-P", "16", "4", path)
    info = run("aapt", "dump", "badging", path)
    activity = APPLICATION + (".wear" if watch else "") + ".MainActivity"
    for token in (
        f"package: name='{APPLICATION}' versionCode='{VERSION_CODES[variant]}' versionName='{VERSION}'",
        f"sdkVersion:'{30 if watch else 26}'", "targetSdkVersion:'37'",
        "application: label='Aether Omni'", f"launchable-activity: name='{activity}'",
        "uses-feature: name='android.hardware.type.watch'" if watch else
        "uses-feature-not-required: name='android.hardware.camera'",
    ):
        require(token in info, f"Missing manifest entry {token}")
    require("application-debuggable" not in info and "testOnly" not in info, "Not a release build")
    allowed = {APPLICATION + ".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"}
    if not watch:
        allowed.add("android.permission.CAMERA")
    require(set(re.findall(r"uses-permission[^:]*: name='([^']+)'", info)) == allowed,
            "Unexpected permissions. Check aapt dump permissions.")
    with ZipFile(path) as apk:
        require(apk.testzip() is None, "Corrupt ZIP")
        filenames = apk.namelist()
        require(len(filenames) == len(set(filenames)), "Duplicate paths in package")
        libraries = [name for name in filenames if name.startswith("lib/") and name.endswith(".so")]
        abis = {"arm64-v8a"} if topics else {"arm64-v8a", "armeabi-v7a", "x86", "x86_64"}
        require({name.split("/")[1] for name in libraries} == abis, "Check CPU support")
        for lib in libraries:
            if lib.split("/")[1] in ("arm64-v8a", "x86_64"):
                aligned(apk.read(lib), lib)
        require(not any(name.startswith("assets/study-") for name in filenames), "Test data in app")
        require(topics == any("onnxruntime" in name for name in libraries), "Wrong runtime")
        if topics:
            for name, _, expected in ASSETS:
                asset = "assets/topics/" + name
                require(hashlib.sha256(apk.read(asset)).hexdigest() == expected, "Unexpected " + asset)
            require(apk.getinfo("assets/topics/model.onnx").compress_type == ZIP_STORED, "Model must be mappable")
            for name in ("MiniLM-Apache-2.0.txt", "NOTICE.txt"):
                require(apk.read("assets/topics/" + name), "Missing " + name)
        else:
            require(not any(name.startswith("assets/topics/") for name in filenames), "Unexpected model data")
    print(f"{variant}: {Path(path).stat().st_size:,} bytes, {len(abis)} ABIs. APK checks passed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("variant", choices=("phone", "lite", "wear"))
    parser.add_argument("path")
    parser.add_argument("--signed", action="store_true", help="Also require the published signing certificate")
    args = parser.parse_args()
    verify(args.variant, args.path, args.signed)
