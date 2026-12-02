#!/usr/bin/env bash
# Publishes a Menubar release on GitHub: sets the version, builds, zips,
# tags, pushes and uploads. Menubar's updater (About › Check Now, and Check
# for Updates… in its menu) installs the newest release from there.
#
# Usage:
#   Extras/release.sh 0.2.0                  # release 0.2.0, notes from the commits since the last release
#   Extras/release.sh 0.2.0 --notes FILE     # with these notes (Markdown) instead
#   Extras/release.sh 0.2.0 --dry-run        # build and zip only: no commit, tag, push or upload
#
# Afterwards build.noindex keeps only this release's zip, notes and log, and
# Xcode's compilation cache is cleared once it passes CACHE_LIMIT_GB (in
# Extras/build-folder.sh).
#
# Needs a clean working tree, the GitHub CLI signed in to the releases
# repository's owner, and the source repository as the remote named origin.
# The tag goes to origin with the branch; the zip goes to the releases
# repository (MENUBAR_UPDATE_REPOSITORY), which must be private: the builds
# contain PlatformRuntimeKit, which a modified build may not be handed out
# with. Menubar's tags start with "v" (v0.2.0); Thaw's own tags don't.
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "error: $*" >&2; exit 1; }
setting() { sed -n "s/^$1 *= *//p" "$2" | tail -1; }

VERSION=""
NOTES_FILE=""
DRY_RUN=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --notes) NOTES_FILE=${2:?--notes needs a file}; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -*) die "unknown option: $1" ;;
        *) [[ -z "$VERSION" ]] || die "give one version"; VERSION=$1; shift ;;
    esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] \
    || die "usage: Extras/release.sh <version, such as 0.2.0> [--notes FILE] [--dry-run]"
[[ -z "$NOTES_FILE" || -f "$NOTES_FILE" ]] || die "no notes file at $NOTES_FILE"

REPO=$(setting MENUBAR_UPDATE_REPOSITORY Extras/Menubar.xcconfig)
CURRENT=$(setting MENUBAR_RELEASE_VERSION Extras/Version.xcconfig)
TAG="v$VERSION"
BRANCH=$(git branch --show-current)

if [[ "$DRY_RUN" -eq 0 ]]; then
    [[ "$REPO" == */* ]] || die "set MENUBAR_UPDATE_REPOSITORY in Extras/Menubar.xcconfig"
    [[ -n "$BRANCH" ]] || die "check out a branch first"
    [[ -z "$(git status --porcelain)" ]] || die "commit your changes first: a release is built from a commit"
    git remote get-url origin >/dev/null 2>&1 || die "add the source repository as the remote named origin"
    ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || die "$TAG already exists"
    if [[ "$VERSION" != "$CURRENT" ]]; then
        [[ "$(printf '%s\n%s\n' "$CURRENT" "$VERSION" | sort -V | tail -1)" == "$VERSION" ]] \
            || die "$VERSION is older than $CURRENT"
    fi
    GH_TOKEN=$(gh auth token --hostname github.com --user "${REPO%%/*}" 2>/dev/null \
        || gh auth token --hostname github.com 2>/dev/null || true)
    [[ -n "$GH_TOKEN" ]] || die "sign in to GitHub with: gh auth login"
    export GH_TOKEN
    [[ "$(gh repo view "$REPO" --json visibility --jq .visibility 2>/dev/null)" == PRIVATE ]] \
        || die "$REPO must be a private repository you can see: the builds contain PlatformRuntimeKit (Extras/README.md)"
    ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 || die "$TAG is already on GitHub"

    # The version is committed first, so the build is stamped with the commit the tag names.
    if [[ "$VERSION" != "$CURRENT" ]]; then
        sed -i '' "s/^MENUBAR_RELEASE_VERSION *=.*/MENUBAR_RELEASE_VERSION = $VERSION/" Extras/Version.xcconfig
        git commit -q -m "Menubar $VERSION" -- Extras/Version.xcconfig
        echo "Committed version $VERSION"
    fi
fi

DERIVED="$PWD/build.noindex"
OUT="$DERIVED/Releases"
LOG="$OUT/build-$VERSION.log"
mkdir -p "$OUT"

# shellcheck source=Extras/build-folder.sh
source Extras/build-folder.sh

# Run after a release, or a dry run, that got as far as its zip, so the build
# folder doesn't grow release after release. Every published zip is on GitHub;
# a failed build keeps everything, its log included.
tidy_build_folder() {
    find "$OUT" -maxdepth 1 -type f ! -name "*-$VERSION.*" -delete
    trim_compilation_cache "$DERIVED"
}
export MENU_BAR_MODEL_PATH="$PWD/packages/MenuBarModel"

echo "Building Menubar $VERSION. Log: $LOG"
if ! xcodebuild \
    -project Thaw.xcodeproj -scheme Thaw -configuration Release \
    -destination 'platform=macOS' \
    -xcconfig Extras/Menubar.xcconfig \
    -derivedDataPath "$DERIVED" \
    -onlyUsePackageVersionsFromResolvedFile \
    -allowProvisioningUpdates \
    MENUBAR_VERSION_OVERRIDE="$VERSION" MENUBAR_BUILD_KIND_OVERRIDE=release \
    build > "$LOG" 2>&1; then
    grep -E 'error:|BUILD FAILED' "$LOG" | tail -20 >&2
    exit 1
fi

APP="$DERIVED/Build/Products/Release/Menubar.app"
[[ -d "$APP" ]] || die "build product not found: $APP"
codesign --verify --deep --strict "$APP"
BUILT=$(/usr/libexec/PlistBuddy -c 'Print :MenubarVersion' "$APP/Contents/Info.plist")
[[ "$BUILT" == "$VERSION" ]] || die "the app was built as $BUILT, not $VERSION"
KIND=$(/usr/libexec/PlistBuddy -c 'Print :MenubarBuildKind' "$APP/Contents/Info.plist")
[[ "$KIND" == release ]] || die "the app was built as a $KIND build, not a release"

ZIP="$OUT/Menubar-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "Zipped $ZIP ($(du -h "$ZIP" | cut -f1 | tr -d ' '))"
# Xcode registers what it builds with LaunchServices; keep the build folder's
# copy out of the Mac's apps.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" || true

if [[ "$DRY_RUN" -eq 1 ]]; then
    tidy_build_folder
    echo "Dry run: nothing was committed, tagged or uploaded."
    exit 0
fi

NOTES="$OUT/notes-$VERSION.md"
if [[ -n "$NOTES_FILE" ]]; then
    cp "$NOTES_FILE" "$NOTES"
else
    # The commits since the last Menubar release, or since Thaw's main for the first.
    PREVIOUS=$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || git merge-base HEAD main 2>/dev/null || true)
    THAW=$(grep -m1 -o 'MARKETING_VERSION = [^;]*' Thaw.xcodeproj/project.pbxproj | sed 's/.*= //; s/"//g')
    {
        echo "Based on Thaw $THAW."
        echo
        [[ -z "$PREVIOUS" ]] || git log --no-merges --format='- %s' "$PREVIOUS..HEAD" | grep -v -E '^- Menubar [0-9]' || true
    } > "$NOTES"
fi

git tag -a "$TAG" -m "Menubar $VERSION"
git push -q origin "$BRANCH" "$TAG"
PRERELEASE=()
[[ "$VERSION" == *-* ]] && PRERELEASE=(--prerelease)
# The releases repository holds no source, so GitHub makes the release's tag
# there on its default branch; the tag that names the source is origin's.
gh release create "$TAG" "$ZIP" --repo "$REPO" \
    --title "Menubar $VERSION" --notes-file "$NOTES" ${PRERELEASE[@]+"${PRERELEASE[@]}"}
echo "Published https://github.com/$REPO/releases/tag/$TAG"
tidy_build_folder
