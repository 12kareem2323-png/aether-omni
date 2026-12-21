"""Stage a pinned, local-only sentence model for the optional arm64 Android build."""
from hashlib import sha256
from pathlib import Path
from shutil import copyfile
from tempfile import NamedTemporaryFile
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[2]
STAGE = ROOT / ".models"
MINILM = ("https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/"
          "1110a243fdf4706b3f48f1d95db1a4f5529b4d41/")
ORT = "https://raw.githubusercontent.com/microsoft/onnxruntime/v1.28.0/"
ASSETS = [
    ("model.onnx", MINILM + "onnx/model_qint8_arm64.onnx",
     "4278337fd0ff3c68bfb6291042cad8ab363e1d9fbc43dcb499fe91c871902474"),
    ("vocab.txt", MINILM + "vocab.txt",
     "07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3"),
    ("ONNX-LICENSE.txt", ORT + "LICENSE",
     "2f07c72751aed99790b8a4869cf2311df85a860b22ded05fa22803587a48922c"),
    ("ONNX-ThirdPartyNotices.txt", ORT + "ThirdPartyNotices.txt",
     "0e07b95f3a8d6230037707c5c4a2b554d12c4cb67369669ac255635528ffcee2"),
]


def fetch(path, url, digest):
    if path.is_file() and sha256(path.read_bytes()).hexdigest() == digest:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = NamedTemporaryFile(dir=path.parent, delete=False)
    try:
        with temp, urlopen(Request(url, headers={"User-Agent": "Aether-Android-build"}), timeout=90) as src:
            if not src.geturl().startswith("https://"):
                raise ValueError("Expected HTTPS")
            while chunk := src.read(65536):
                if temp.tell() + len(chunk) > 24_000_000:
                    raise ValueError("Unexpected asset size")
                temp.write(chunk)
        if sha256(Path(temp.name).read_bytes()).hexdigest() != digest:
            raise ValueError("Unexpected SHA-256 for " + path.name)
        Path(temp.name).replace(path)
    finally:
        Path(temp.name).unlink(missing_ok=True)


def stage():
    bundle = STAGE / "assets" / "topics"
    for file, url, checksum in ASSETS:
        fetch(bundle / file, url, checksum)
    copyfile(REPO / "docs/model-licences/Qwen-Apache-2.0.txt", bundle / "MiniLM-Apache-2.0.txt")
    (bundle / "NOTICE.txt").write_text(
        "Sentence Transformers all-MiniLM-L6-v2, Apache 2.0. Unmodified quantized ARM64 weights and vocabulary.\n"
        + MINILM + "\nONNX Runtime 1.28.0, MIT. See the licence and third-party notices in this folder.\n",
        encoding="utf-8")
    trials = STAGE / "test-assets"
    trials.mkdir(parents=True, exist_ok=True)
    for data in ("study-cases.json", "study-holdout.json"):
        copyfile(REPO / "tests/trials" / data, trials / data)
    print("Verified MiniLM and ONNX notices. Build with -Ptopics=true.")


if __name__ == "__main__":
    stage()
