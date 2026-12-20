#!/usr/bin/env bash
# Authoring job only. Refuse to write to the website or a native resource folder.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
repo="$(cd "$here/../../.." && pwd -P)"
if [[ $# != 1 || -z $1 || -e $1 || -L $1 ]]; then
    echo "Choose a new export directory outside the checkout." >&2
    exit 2
fi
parent="$(cd "$(dirname "$1")" && pwd -P)"
dest="$parent/$(basename "$1")"
if [[ $dest == "$repo" || $dest == "$repo/"* ]]; then
    echo "Use an external output directory. Promote only reviewed exports." >&2
    exit 2
fi
python_bin="${PYTHON:-python3}"
"$python_bin" -c 'import manim; assert manim.__version__ == "0.22.1", manim.__version__'
command -v ffprobe >/dev/null
command -v ffmpeg >/dev/null
stage=$(mktemp -d "$parent/.aether-movie.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
cp "$here/moments.py" "$stage/"
(
    cd "$stage"
    "$python_bin" -m manim render --renderer cairo --disable_caching --progress_bar none \
        -v WARNING -r 1280,720 --fps 24 -o balanced.mp4 moments.py Moments
    mkdir -m 755 output
    ffmpeg -nostdin -v error -i media/videos/moments/720p24/balanced.mp4 \
        -map 0:v:0 -c:v copy -movflags +faststart output/moments.mp4
    ffprobe -v error -count_frames -select_streams v:0 -show_streams -of json output/moments.mp4 \
        | "$python_bin" -c 'import json,sys
s=json.load(sys.stdin)["streams"][0]
assert (s["codec_name"], s["width"], s["height"], s["pix_fmt"])==("h264",1280,720,"yuv420p")
assert s["avg_frame_rate"]=="24/1" and int(s["nb_read_frames"])==408 and float(s["duration"])==17'
    cp "$repo/docs/assets/studio/moments.vtt" output/
)
mkdir "$dest"
mv "$stage/output/moments.mp4" "$stage/output/moments.vtt" "$dest/"
printf 'Rendered 408 frames at 24 fps. Review the video and captions in %s\n' "$dest"
