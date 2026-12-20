#!/usr/bin/env python3
"""Exercise both directions of a paired iPhone and Watch without using real notes.

Run on a Mac with Xcode. Pass two already paired simulator UDIDs, phone first.
The test uses separate bundle identifiers and a new data container per run.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import plistlib
import re
from pathlib import Path
import subprocess
import tempfile
import threading
import time
import uuid


def run(*cmd, capture=False, timeout=900):
    return subprocess.run(cmd, timeout=timeout, check=True, text=True,
                          stdout=subprocess.PIPE if capture else None).stdout


def sim(*args, capture=False):
    return run("xcrun", "simctl", *args, capture=capture)


def container(device, identifier):
    assert re.fullmatch(r"local\.aetheromni\.mobile\.paircheck[0-9a-f]{10}(\.watchkitapp)?", identifier)
    location = Path(sim("get_app_container", device, identifier, "data", capture=True).strip())
    assert location.is_absolute() and device in location.parts
    return location


def relay(phone, watch, stop, resolve=None):
    """Deliver only the two sandboxed test binaries' outgoing packets.

    This exercises application logic when Apple's Simulator service cannot
    connect the pair. It is not a test of WCSession delivery.
    """
    paths = [d / "Library/Application Support/Trial" for d in (phone, watch)]
    count = [0, 0]
    recheck = time.monotonic() + 1
    while not stop.wait(.15):
        # Xcode can reinstall the application under test when the Watch UI
        # runner starts. That moves its data container to a different UUID.
        # Never scan other simulators. Re-resolve just these two bundle IDs.
        if resolve and time.monotonic() >= recheck and any(not (p / "out").is_file() for p in paths):
            recheck = time.monotonic() + 2
            try:
                paths = [d / "Library/Application Support/Trial" for d in resolve()]
            except subprocess.CalledProcessError:
                continue
        for i, (source, dest) in enumerate((paths, paths[::-1])):
            if not (source / "out").is_file() or not (dest / "out").is_file():
                continue
            original = source / "out"
            received = dest / "in"
            if original.is_symlink() or source.is_symlink() or dest.is_symlink() or received.is_symlink():
                raise RuntimeError("Unexpected link in test container")
            body = original.read_bytes()
            if not 0 < len(body) <= 56 * 1024:
                raise RuntimeError("Invalid packet length")
            if received.exists() and body == received.read_bytes():
                continue
            with tempfile.NamedTemporaryFile(dir=dest, delete=False) as scratch:
                scratch.write(body)
            os.replace(scratch.name, received)
            count[i] += 1
    print("Simulator test packets, phone and watch:", count, flush=True)
    return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phone", type=uuid.UUID)
    parser.add_argument("watch", type=uuid.UUID)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--resume-test", help="Isolated paircheck suffix, to verify an earlier queued capture")
    parser.add_argument("--relay", action="store_true",
                        help="Use explicit simulator test transport. Does not verify WatchConnectivity.")
    args = parser.parse_args()
    phone, watch = (str(x).upper() for x in (args.phone, args.watch))
    pairs = json.loads(sim("list", "pairs", "-j", capture=True))["pairs"]
    assert any(record["phone"]["udid"] == phone and record["watch"]["udid"] == watch
               for record in pairs.values()), "Choose an existing phone and Watch pair."
    output = (args.output or Path(tempfile.mkdtemp(prefix="AetherPair-"))).resolve()
    output.mkdir(parents=True, exist_ok=True)
    os.chdir(Path(__file__).resolve().parents[2] / "apps/apple/Companion")
    token = args.resume_test or (".paircheck" + uuid.uuid4().hex[:10])
    if not re.fullmatch(r"\.paircheck[0-9a-f]{10}", token):
        raise ValueError("Use a test application suffix only.")
    (output / "suffix.txt").write_text(token)
    phone_id = "local.aetheromni.mobile" + token
    watch_id = phone_id + ".watchkitapp"
    print(f"Pair check in {output}", flush=True)
    print("Transport:", "simulator file relay (no WCSession)" if args.relay else "WatchConnectivity", flush=True)
    derived = output.parent / "PairBuild"
    products = derived / "Build/Products"
    build = ["xcodebuild", "-project", "Aether.xcodeproj", "-configuration", "Debug",
             "-derivedDataPath", derived, "-parallel-testing-enabled", "NO", "-jobs", "2", "ONLY_ACTIVE_ARCH=YES",
             "AETHER_TEST_SUFFIX=" + token, "SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG AETHER_PAIR_TEST"
             + (" AETHER_TEST_RELAY" if args.relay else "")]
    run(*build, "-scheme", "Aether", "-destination", f"platform=iOS Simulator,id={phone}", "build")
    for device, bundle, target in [
        (phone, "Debug-iphonesimulator/Aether.app", phone_id),
        (watch, "Debug-watchsimulator/AetherWatch.app", watch_id),
    ]:
        package = products / bundle
        meta = plistlib.loads((package / "Info.plist").read_bytes())
        assert meta["CFBundleIdentifier"] == target
        if device == watch:
            assert meta["WKCompanionAppBundleIdentifier"] == phone_id
        sim("bootstatus", device, "-b")
    for device, bundle in [(phone, "Debug-iphonesimulator/Aether.app"), (watch, "Debug-watchsimulator/AetherWatch.app")]:
        sim("install", device, products / bundle)
    sim("launch", "--terminate-running-process", phone, phone_id)
    def resolve():
        return container(phone, phone_id), container(watch, watch_id)

    phone_data, watch_data = resolve()
    stop = threading.Event()
    with concurrent.futures.ThreadPoolExecutor(max_workers=1) as executor:
        if args.relay:
            exchange = executor.submit(relay, phone_data, watch_data, stop, resolve)
        try:
            run(*build, "-scheme", "AetherWatch", "-destination", f"platform=watchOS Simulator,id={watch}",
                "-resultBundlePath", output / "Pair.xcresult",
                "-only-testing:AetherWatchUITests/WristUITests/testReviewFromPhone", "test")
        finally:
            stop.set()
            if args.relay:
                sent = exchange.result()
        if args.relay:
            assert min(sent) > 0, "No exchange took place."
    phone_data, watch_data = resolve()
    queue = Path("Library/Application Support/Capture/Delivery.plist")
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        docs = sorted(f.read_text() for f in (phone_data / "Documents/Aether Notes").glob("*.md"))
        if all((d / queue).is_file() for d in (watch_data, phone_data)):
            incoming, outgoing = (plistlib.loads((d / queue).read_bytes()) for d in (phone_data, watch_data))
            if (not incoming["reviews"] and not outgoing["approvals"] and not outgoing["queued"]
                    and len(incoming["receipts"]) == 2 and len(docs) == 2):
                break
        time.sleep(1)
    else:
        raise SystemExit("Phone did not acknowledge the capture and approval. Check simulator pairing.")
    assert docs == ["- [ ] Review beam reactions\n", "From the wrist\n"]
    assert len(list((phone_data / queue.parent / "Receipts").iterdir())) == 2
    print("PASS", "(test relay)" if args.relay else "(WCSession)",
          "1 wrist note + 1 approved phone task, exact Markdown, both receipts, empty outbox.")
    # These are disposable test-only packages with a fresh random suffix. Never remove Aether.
    for device, target in [(watch, watch_id), (phone, phone_id)]:
        if target.startswith("local.aetheromni.mobile.paircheck") and token in target:
            sim("uninstall", device, target)


if __name__ == "__main__":
    main()
