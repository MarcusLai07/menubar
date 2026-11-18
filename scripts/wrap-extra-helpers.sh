#!/bin/zsh
# Xcode build phase: wraps the embedded ThawExtraHelper executable into one
# .app per Apple menu extra, for the Space indicator and per third-party stand-in
# slot, then removes the bare copy. Each bundle needs its own identifier,
# because macOS 27 conceals status items per bundle.
set -euo pipefail
extras="${TARGET_BUILD_DIR}/${CONTENTS_FOLDER_PATH}/Library/Extras"
exe="$extras/ThawExtraHelper"
[[ -f $exe ]] || { echo "warning: wrap-extra-helpers: $exe not found"; exit 0; }
identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"
# Bundles named with another prefix (the Menubar fork names them after itself)
# stay behind in an incremental build.
[[ "${THAW_HELPER_NAME_PREFIX:-Thaw}" == Thaw ]] || rm -rf "$extras"/"Thaw "*.app(N)
for role in focus timemachine timer airdrop nowplaying user textinput space slot1 slot2 slot3 slot4 slot5 slot6; do
    "${SRCROOT}/scripts/assemble-extra-helper.sh" "$exe" "$extras" "${PRODUCT_BUNDLE_IDENTIFIER}" "$role" "$identity"
done
# The Menubar fork's own widgets, one bundle each so each hides and moves on its own.
# Earlier builds made numbered "Menubar Widget N" bundles; an incremental build keeps them.
rm -rf "$extras"/"Menubar Widget "*.app(N)
for role in workspaces lights visualizer; do
    "${SRCROOT}/scripts/assemble-extra-helper.sh" "$exe" "$extras" "${PRODUCT_BUNDLE_IDENTIFIER}" "$role" "$identity"
done
rm -f "$exe"
