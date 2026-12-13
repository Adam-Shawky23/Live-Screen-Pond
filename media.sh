#!/bin/bash
# Makes the pictures and videos in media/ from the real pond. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
koi="$(swift build -c release --show-bin-path)/KoiPond"
mkdir -p media
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

video() {   # name, scene, start, seconds
  "$koi" --film "$2" "$3" "$4" | ffmpeg -y -loglevel error -f rawvideo -pix_fmt bgr0 -s 3420x2214 -r 30 -i - \
    -vf "scale=1280:828:flags=area:out_color_matrix=bt709" -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -c:v libx264 -preset slow -crf 29 -pix_fmt yuv420p -movflags +faststart "media/$1.mp4"
}
loop() {    # name, video, start, seconds: a small silent loop that plays inside the README
  ffmpeg -y -loglevel error -ss "$3" -t "$4" -i "media/$2.mp4" -filter_complex \
    "fps=12,scale=480:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" "media/$1.gif"
}
photo() {   # name, seconds swimming, seconds dancing, [slow]
  "$koi" --snapshot "$work/$1.png" "${@:2}"
  ffmpeg -y -loglevel error -i "$work/$1.png" -vf "scale=1600:-1:flags=area" -q:v 3 "media/$1.jpg"
}

close() {   # new name, photo it is cut from, left, top
  ffmpeg -y -loglevel error -i "$work/$2.png" -vf "crop=1500:971:$3:$4,scale=1200:-1" -q:v 3 "media/$1.jpg"
}

video mouse mouse 0 13
video party party 0 60
video love-me-not slow 0 90
loop mouse mouse 1.5 7
loop party party 4 7
loop love-me-not love-me-not 32 8
photo swimming 12 0
photo playing-dead 12 -2
photo party-singer 12 9
photo party-flower 12 113
photo slow-solo 12 16 slow
photo slow-pair 12 46 slow
photo slow-flower 12 60 slow
photo slow-wings 12 112 slow
photo slow-galaxy 12 170 slow
close singer-close party-singer 350 750
close playing-dead-close playing-dead 700 950
