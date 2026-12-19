"""Build private evaluation clips in the supplied scratch directory. Never commit the corpus."""
import hashlib
import os
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import urlencode, urlparse
from urllib.request import urlopen
import wave

MIT = "https://ocw.mit.edu/courses/8-01sc-classical-mechanics-fall-2016/"
VAD = "https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/"
VIDEO = "https://archive.org/download/MIT8.01F16/MIT8_01F16_L0{}v01_360p.mp4"
CLIPS = {
    2: ("5f67fddbe70354d7931daea08780604e_xZn4l1TSvPQ.vtt",
        "8e8718407973b9e69270f0fa4debf0ff9baa46d1875b3b6bf8f6e54d44658206",
        "3c0c7e71eed42441d7f95a3b2a04b913b2c9a9ab96c41cccd8c88e30ef3108aa",
        [0, 21, 42, 53, 64]),
    4: ("e229d3465ff15609a25386a64845f9ce_89SjJv30kGU.vtt",
        "f0c75a8d659261c70111ab2ec38ed0bc9d9cdef8a6ec6ac339799acb3bb66ac5",
        "01b8f87f47beb6e976247e7d0bd93c426c3c1087ab20220ec5e83626df8420ec",
        [0, 21, 40, 60, 76, 86]),
}


def download(url, path, expected):
    content = path.read_bytes() if path.exists() else urlopen(url, timeout=90).read()
    if hashlib.sha256(content).hexdigest() != expected:
        raise ValueError(f"Unexpected file {path.name}")
    if not path.exists():
        path.write_bytes(content)
    return content


def seconds(s):
    h, m, t = s.split(":")
    return int(1000 * (3600 * int(h) + 60 * int(m))) + round(1000 * float(t))


def decode(path, start=0, end=None):
    args = ["-ss", str(start / 1000)]
    if end is not None:
        args.extend(["-t", str((end - start) / 1000)])
    return subprocess.check_output([os.environ.get("AETHER_FFMPEG", "ffmpeg"), "-loglevel", "error", "-nostdin", "-i", str(path),
                                    *args, "-ar", "16000", "-ac", "1", "-f", "s16le", "-"])


HOLDOUT = {
    6: ("f3fba7065d6f5c9396ce81c5c0f9e871_IV9NhNIrrDw.vtt",
        "e573af8dc032cdee5c224a7a83aebebeee2e5fc882e18ddf6728f5ef06d7d9c6",
        "139389f6d6108d13d88b5648259c715ffed030fed46b5a8504eceb7c115699a5",
        [0, 17, 31, 44, 57]),
    8: ("cc50980b55055b5e8c8cad1fd296cbe9_uo86ir31pn0.vtt",
        "92b7a39cbd1bf27209af34b0783f8a276d2698721fc5e2bc1e9ad94351812b1e",
        "ebbca7a0dbc0e16c0edfe63e5a7aa628300bd46e38bd76dc0d329bb7190fa902",
        [0, 18, 35, 50, 66]),
}


def build(target, holdout=False, physics_only=False):
    target.mkdir(parents=True, exist_ok=True)
    manifest = {}
    for version, sha in [("5.1.2", "29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf"),
                         ("6.2.0", "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987")]:
        name = f"ggml-silero-v{version}.bin"
        download(VAD + name, target / name, sha)

    def store(name, pcm, cues, source):
        with wave.open(str(target / (name + ".wav")), "wb") as f:
            f.setparams((1, 2, 16000, 0, "NONE", "NONE"))
            f.writeframes(pcm)
        manifest[name] = dict(ms=len(pcm) / 32, sha=hashlib.sha256(pcm).hexdigest(),
                              cues=cues, source=source)

    for n, (vtt, checksum, mp4checksum, cuts) in (HOLDOUT if holdout else CLIPS).items():
        raw = download(MIT + vtt, target / f"mit-{n}.vtt", checksum)
        mp4 = target / f"mit-{n}.mp4"
        download(VIDEO.format(n), mp4, mp4checksum)
        all_cues = []
        for cue in raw.decode("utf8").strip().split("\n\n"):
            if "-->" in cue:
                stamp, *lines = cue.splitlines()
                t, u = map(seconds, stamp.split(" --> "))
                all_cues.append((t, u, " ".join(lines)))
        assert len(all_cues) == cuts[-1]
        for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
            start = all_cues[a - 1][1] if a else 0
            end = all_cues[b - 1][1]
            assert 0 < end - start <= 60000
            store(f"physics-{n}-{i}", decode(mp4, start, end),
                  [(t - start, u - start, text) for t, u, text in all_cues[a:b]],
                  [n, start, end])

    # Fixed indices in the OpenSLR clean test split, same distribution for each run.
    for offset in (() if physics_only else (150, 760, 1350, 2070, 2550) if holdout else (0, 500, 1100, 1800, 2400)):
        params = dict(dataset="openslr/librispeech_asr", config="other" if holdout else "clean",
                      split="test", offset=offset, length=5)
        url = "https://datasets-server.huggingface.co/rows?" + urlencode(params)
        info = target / f"libri-{offset}.json"
        if info.exists():
            records = json.loads(info.read_text())
        else:
            records = []
            for item in json.loads(urlopen(url, timeout=30).read())["rows"]:
                data = item["row"]
                remote = data["audio"][0]["src"]
                parts = urlparse(remote)
                if parts.scheme != "https" or parts.hostname != "datasets-server.huggingface.co":
                    raise ValueError("Check LibriSpeech audio host")
                clip = data["id"]
                if not re.fullmatch(r"\d+-\d+-\d+", clip):
                    raise ValueError("Check LibriSpeech clip ID")
                # Do not persist short-lived access URLs.
                audio = urlopen(remote, timeout=45).read()
                (target / (clip + ".audio")).write_bytes(audio)
                records.append((clip, data["text"], hashlib.sha256(audio).hexdigest()))
            info.write_text(json.dumps(records, indent=2))
        pcm, cues, clips = bytes(32000), [], []
        for clip, text, sha in records:
            path = target / (clip + ".audio")
            assert hashlib.sha256(path.read_bytes()).hexdigest() == sha
            frames = decode(path)
            if len(pcm) + len(frames) > 59000 * 32:
                break
            clips.append(clip)
            cues.append((len(pcm) / 32, (len(pcm) + len(frames)) / 32, text))
            pcm += frames + bytes(32000)
        assert clips
        store(f"reading-{offset}", pcm, cues, clips)
    # One true pause, one pause with short non-vocal transients.
    store("pause", bytes(12 * 32000), [], [])
    noise = bytearray(12 * 32000)
    for i in range(2, 20):
        at = 16000 * i
        noise[at:at + 440] = b"\x00\x12\x00\xef" * 110
    store("taps", noise, [], [])
    (target / "manifest.json").write_text(json.dumps(manifest, indent=2))
    print("clips", len(manifest), "duration", sum(x["ms"] for x in manifest.values()) / 1000)


if __name__ == "__main__":
    build(Path(sys.argv[1]), "--holdout" in sys.argv)
