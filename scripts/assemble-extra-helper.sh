#!/bin/zsh
# Wraps the ThawExtraHelper executable into one .app per Apple menu extra.
# Usage: assemble-extra-helper.sh <executable> <output dir> <parent bundle id> <role> [signing identity]
set -euo pipefail
exe=$1 out=$2 parent=$3 role=$4 identity=${5:--}
# The Menubar fork sets THAW_HELPER_NAME_PREFIX (Extras/Menubar.xcconfig); the
# app finds these bundles by the same names (ExtraHelperNames.prefix).
prefix=${THAW_HELPER_NAME_PREFIX:-Thaw}
case $role in
  focus) name="$prefix Focus" symbol=moon ;;
  timemachine) name="$prefix Time Machine" symbol=clock.arrow.trianglehead.counterclockwise.rotate.90 ;;
  timer) name="$prefix Timer" symbol=timer ;;
  airdrop) name="$prefix AirDrop" symbol=dot.radiowaves.left.and.right ;;
  nowplaying) name="$prefix Now Playing" symbol=play.circle ;;
  user) name="$prefix User Switcher" symbol=person.crop.circle ;;
  textinput) name="$prefix Text Input" symbol=keyboard ;;
  space) name="$prefix Space" symbol=square.stack ;;
  slot[1-6]) name="$prefix Stand-In ${role#slot}" symbol=square.dashed ;;
  workspaces) name="Workspaces" symbol=rectangle.3.group ;;
  lights) name="Mic & Camera" symbol=record.circle ;;
  visualizer) name="Visualizer" symbol=waveform ;;
  *) echo "unknown role $role" >&2; exit 1 ;;
esac
# The visualizer listens to the system's sound output through a Core Audio tap.
# macOS asks before allowing that, giving this reason, and the hardened runtime
# needs the audio-input entitlement for it.
audio_keys=""
entitlements=()
if [[ $role == visualizer ]]; then
  audio_keys="  <key>NSAudioCaptureUsageDescription</key><string>Visualizer listens to what your Mac is playing to draw its bars. The sound is only measured in memory: it is never recorded, played or sent anywhere.</string>"
  entitlements_file=$(mktemp -t visualizer-entitlements)
  cat > "$entitlements_file" <<ENTITLEMENTS
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.device.audio-input</key><true/>
</dict>
</plist>
ENTITLEMENTS
  entitlements=(--entitlements "$entitlements_file")
fi
app="$out/$name.app"
# The name goes into XML below, where a bare "&" (as in "Mic & Camera") is invalid.
xml_name=${name//&/&amp;}
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$exe" "$app/Contents/MacOS/ThawExtraHelper"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ThawExtraHelper</string>
  <key>CFBundleIdentifier</key><string>$parent.extra.$role</string>
  <key>CFBundleName</key><string>$xml_name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>ThawExtraSymbol</key><string>$symbol</string>
$audio_keys
</dict>
</plist>
PLIST
# Ad-hoc signatures cannot carry a secure timestamp; real ones need one to notarize.
timestamp=--timestamp
[[ $identity == - ]] && timestamp=--timestamp=none
codesign --force --sign "$identity" --options runtime $timestamp "${entitlements[@]}" "$app"
if [[ -n ${entitlements_file:-} ]]; then
  rm -f "$entitlements_file"
fi
echo "$app"
