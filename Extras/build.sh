#!/usr/bin/env bash
# Builds Menubar (our Thaw fork) and installs it as /Applications/Menubar.app.
# macOS 27 only treats a status item as the app's own when the app runs from
# /Applications, so it is always installed there.
#
# Usage:
#   Extras/build.sh            # build and install; restarts it only if it was running
#   Extras/build.sh --launch   # also quit any running copy and launch the new one
#   Extras/build.sh --debug    # Debug configuration
#
# After a good build, Xcode's compilation cache in build.noindex is cleared
# once it passes CACHE_LIMIT_GB (in Extras/build-folder.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=Extras/build-folder.sh
source Extras/build-folder.sh

CONFIG=Release
LAUNCH=0
for arg in "$@"; do
    case "$arg" in
        --debug) CONFIG=Debug ;;
        --launch) LAUNCH=1 ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

APP_NAME=Menubar
DEST="/Applications/$APP_NAME.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
DERIVED="$PWD/build.noindex"
LOG="$DERIVED/build.log"
mkdir -p "$DERIVED"
export MENU_BAR_MODEL_PATH="$PWD/packages/MenuBarModel"

echo "Building $APP_NAME ($CONFIG). Log: $LOG"
if ! xcodebuild \
    -project Thaw.xcodeproj -scheme Thaw -configuration "$CONFIG" \
    -destination 'platform=macOS' \
    -xcconfig Extras/Menubar.xcconfig \
    -derivedDataPath "$DERIVED" \
    -onlyUsePackageVersionsFromResolvedFile \
    -allowProvisioningUpdates \
    build > "$LOG" 2>&1; then
    grep -E 'error:|BUILD FAILED' "$LOG" | tail -20 >&2
    exit 1
fi

APP="$DERIVED/Build/Products/$CONFIG/$APP_NAME.app"
[[ -d "$APP" ]] || { echo "error: build product not found: $APP" >&2; exit 1; }
codesign --verify --deep --strict "$APP"
trim_compilation_cache "$DERIVED"

WAS_RUNNING=0
if pgrep -x "$APP_NAME" >/dev/null; then
    WAS_RUNNING=1
    osascript -e "tell application id \"com.marcuslai.Menubar\" to quit" || true
    for _ in {1..10}; do pgrep -x "$APP_NAME" >/dev/null || break; sleep 0.5; done
fi
rm -rf "$DEST"
ditto "$APP" "$DEST"
echo "Installed $DEST"
# Xcode registers what it builds with LaunchServices; leave only the installed
# copy among the Mac's apps.
"$LSREGISTER" -u "$APP" || true

# A running copy had to quit for the install; start the new one in its place,
# so the menu bar isn't left without its manager.
if [[ "$LAUNCH" -eq 1 || "$WAS_RUNNING" -eq 1 ]]; then
    open "$DEST"
    echo "Launched $APP_NAME"
fi
