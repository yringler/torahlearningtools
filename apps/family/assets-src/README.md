# Family app icon and store graphics

Source art for the Torah Learning Tools launcher icon and the Google Play graphics.
Design: an open sefer in cream on a warm brown (#9a4f16) square, with a small gold star above it.

- `icon.svg` - full square icon (1024x1024, opaque). Used for iOS and as the Android legacy icon.
- `icon-foreground.svg` - Android adaptive-icon foreground (1024x1024, transparent). Art sits inside the central 66/108 safe zone. The adaptive background colour is #9A4F16 (`res/values/ic_launcher_background.xml`).
- `feature-graphic.svg` - Play feature graphic (1024x500).

The PNGs are generated, not hand-edited. Edit the SVGs, then re-render.

## Re-render

Headless Chrome renders the SVGs faithfully (ImageMagick's SVG support is not used). Run from the repo root. Intermediate renders go to `apps/family/build/icon-render/` (gitignored).

```sh
CHROME="/c/Program Files/Google/Chrome/Application/chrome.exe"
SRC="$(cd apps/family/assets-src && pwd -W)"   # e.g. C:/Users/.../apps/family/assets-src
SCRATCH=apps/family/build/icon-render
mkdir -p "$SCRATCH"

"$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
  --window-size=1024,1024 --screenshot="$SCRATCH/icon.png" "file:///$SRC/icon.svg"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
  --window-size=1024,1024 --screenshot="$SCRATCH/fg.png" "file:///$SRC/icon-foreground.svg"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars \
  --window-size=1024,500 --screenshot="$SCRATCH/feature.png" "file:///$SRC/feature-graphic.svg"
```

Then scale and write the outputs (ImageMagick 7, `magick`). Opaque outputs use `png:color-type=2` (RGB, no alpha); the foreground keeps alpha.

```sh
R=apps/family
flat() { magick "$1" -filter Lanczos -resize "$2x$2" -background '#9a4f16' -alpha remove -alpha off -define png:color-type=2 "$3"; }
fg()   { magick "$1" -filter Lanczos -resize "$2x$2" -define png:color-type=6 "$3"; }

# Android legacy icons (48/72/96/144/192)
M=$R/android/app/src/main/res
flat "$SCRATCH/icon.png" 48  $M/mipmap-mdpi/ic_launcher.png
flat "$SCRATCH/icon.png" 72  $M/mipmap-hdpi/ic_launcher.png
flat "$SCRATCH/icon.png" 96  $M/mipmap-xhdpi/ic_launcher.png
flat "$SCRATCH/icon.png" 144 $M/mipmap-xxhdpi/ic_launcher.png
flat "$SCRATCH/icon.png" 192 $M/mipmap-xxxhdpi/ic_launcher.png
# Android adaptive foregrounds (108dp per density)
fg "$SCRATCH/fg.png" 108 $M/mipmap-mdpi/ic_launcher_foreground.png
fg "$SCRATCH/fg.png" 162 $M/mipmap-hdpi/ic_launcher_foreground.png
fg "$SCRATCH/fg.png" 216 $M/mipmap-xhdpi/ic_launcher_foreground.png
fg "$SCRATCH/fg.png" 324 $M/mipmap-xxhdpi/ic_launcher_foreground.png
fg "$SCRATCH/fg.png" 432 $M/mipmap-xxxhdpi/ic_launcher_foreground.png

# iOS: each file named in ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json, at its pixel size
I=$R/ios/Runner/Assets.xcassets/AppIcon.appiconset
for spec in 20:Icon-App-20x20@1x 40:Icon-App-20x20@2x 60:Icon-App-20x20@3x 29:Icon-App-29x29@1x 58:Icon-App-29x29@2x 87:Icon-App-29x29@3x 40:Icon-App-40x40@1x 80:Icon-App-40x40@2x 120:Icon-App-40x40@3x 120:Icon-App-60x60@2x 180:Icon-App-60x60@3x 76:Icon-App-76x76@1x 152:Icon-App-76x76@2x 167:Icon-App-83.5x83.5@2x 1024:Icon-App-1024x1024@1x; do
  flat "$SCRATCH/icon.png" "${spec%%:*}" "$I/${spec#*:}.png"
done

# Play listing graphics (not in git: apps/family/build/ is gitignored)
P=$R/build/play-media/en-US/images
mkdir -p "$P"
flat "$SCRATCH/icon.png" 512 "$P/icon.png"
magick "$SCRATCH/feature.png" -background '#fbf6ec' -alpha remove -alpha off -define png:color-type=2 "$P/featureGraphic.png"
```

The Android adaptive wiring lives in `res/mipmap-anydpi-v26/ic_launcher.xml` and `res/values/ic_launcher_background.xml`; those are checked in and do not need re-rendering.
