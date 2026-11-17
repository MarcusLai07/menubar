#!/usr/bin/env bash
# Installs Menubar from its GitHub releases into /Applications, through the
# GitHub CLI: the repository is private, so a download needs a sign-in. Files
# gh downloads aren't quarantined, so macOS opens the app without asking.
# From then on Menubar updates itself (About › Check Now).
#
# Usage:
#   Extras/install.sh                   # the newest release
#   Extras/install.sh 0.2.0             # a given release
#   Extras/install.sh --repo owner/name # from a repository other than the one in Extras/Menubar.xcconfig
#
# A copy already in /Applications is quit and moved to the Trash first.
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "error: $*" >&2; exit 1; }

REPO=$(sed -n 's/^MENUBAR_UPDATE_REPOSITORY *= *//p' Extras/Menubar.xcconfig 2>/dev/null | tail -1 || true)
VERSION=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo) REPO=${2:?--repo needs owner/name}; shift 2 ;;
        -*) die "unknown option: $1" ;;
        *) VERSION=$1; shift ;;
    esac
done
[[ "$REPO" == */* ]] || die "no repository: pass --repo owner/name"
command -v gh >/dev/null || die "install the GitHub CLI first: brew install gh"

GH_TOKEN=$(gh auth token --hostname github.com --user "${REPO%%/*}" 2>/dev/null \
    || gh auth token --hostname github.com 2>/dev/null || true)
[[ -n "$GH_TOKEN" ]] || die "sign in to GitHub with: gh auth login"
export GH_TOKEN

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
echo "Downloading Menubar ${VERSION:-(newest)} from $REPO"
gh release download ${VERSION:+"v$VERSION"} --repo "$REPO" --pattern 'Menubar-*.zip' --dir "$WORK"
ZIP=$(ls "$WORK"/Menubar-*.zip | head -1)
ditto -x -k "$ZIP" "$WORK/unpacked"
NEW="$WORK/unpacked/Menubar.app"
[[ -d "$NEW" ]] || die "the zip has no Menubar.app"
codesign --verify --deep --strict "$NEW"

DEST=/Applications/Menubar.app
if pgrep -x Menubar >/dev/null; then
    osascript -e 'tell application id "com.marcuslai.Menubar" to quit' || true
    for _ in {1..20}; do pgrep -x Menubar >/dev/null || break; sleep 0.5; done
    ! pgrep -x Menubar >/dev/null || die "Menubar didn't quit; quit it and run this again"
fi
if [[ -d "$DEST" ]]; then
    mv "$DEST" "$HOME/.Trash/Menubar $(date +%Y-%m-%d\ %H.%M.%S).app"
    echo "Moved the old copy to the Trash"
fi
ditto "$NEW" "$DEST"
echo "Installed Menubar $(/usr/libexec/PlistBuddy -c 'Print :MenubarVersion' "$DEST/Contents/Info.plist")"
open "$DEST"
