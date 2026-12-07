#!/bin/zsh
# Renders the site's pictures from the app itself: the tool icons, Kanif's icon, the recording
# capsule, the Download Video and Color Picker windows. Uses the developer aids of the compiled
# executable (.build/release/Kanif, made by ./build.sh), which draw off screen at @2x: nothing
# shows on screen and no permission is asked.
#
#   ./site/scripts/render-images.sh      (from the Kanif folder)
set -euo pipefail

cd "$(dirname "$0")/../.."
K=.build/release/Kanif
O=site/public/img
[[ -x $K ]] || { echo "Build Kanif first: ./build.sh" >&2; exit 1; }
mkdir -p $O/icons $O/shots

# The 17 tool icons (192 px) and Kanif's (512 px, plus the 64 px favicon).
for id in zone window screen clip clip-window clip-screen video-zone video-window video-screen \
          text-zone color-picker download-video convert-video convert-image awake hidden sleep; do
  $K --render-icon $id $O/icons/$id.png >/dev/null 2>&1
  sips -Z 192 $O/icons/$id.png --out $O/icons/$id.png >/dev/null
done
$K --render-app-icon $O/icons/kanif.png >/dev/null 2>&1
sips -Z 512 $O/icons/kanif.png --out $O/icons/kanif.png >/dev/null
sips -Z 64 $O/icons/kanif.png --out $O/favicon-64.png >/dev/null

# The recording capsule, cropped to the capsule (the image has a margin for the shadow).
$K --snapshot-hud $O/shots/recording-hud.png >/dev/null 2>&1
sips -c 78 328 --cropOffset 45 46 $O/shots/recording-hud.png --out $O/shots/recording-hud.png >/dev/null

# The Download Video window, empty.
$K --tool download-video --snapshot-window $O/shots/download-video.png >/dev/null 2>&1

# The Color Picker's five views, on the same color: the Pick category's yellow (--cat-pick). If a
# height changes, copy the new one (in points, half the pixels) into VIEWS, src/components/color-window.tsx.
for v in codes harmonies tones contrast history; do
  $K --demo-color "#FFD129" $v --snapshot-window $O/shots/color-$v.png >/dev/null 2>&1
  print "color-$v : $(( $(sips -g pixelHeight $O/shots/color-$v.png | awk '/pixelHeight/ {print $2}') / 2 )) pt"
done

print "Pictures up to date in $O"
