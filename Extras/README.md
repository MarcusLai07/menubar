# Installing, updating and releasing Menubar

Menubar's source is public, but its builds are published as releases in a separate private GitHub repository: the one named by `MENUBAR_UPDATE_REPOSITORY` in `Menubar.xcconfig`, `MarcusLai07/menubar-releases`. You install from there once. After that, Menubar updates itself from the same releases. Anyone else builds Menubar from the source instead (see [Why the builds are private](#why-the-builds-are-private)).

## Install

**With the GitHub CLI** (recommended). Clone the repository, then run:

```sh
Extras/install.sh            # the newest release
Extras/install.sh 0.2.0      # a given release
```

It downloads the release zip, checks the app's signature and quits a running copy. The old copy goes to the Trash. Then it installs Menubar in `/Applications` and opens it.

**From the GitHub page.** Download `Menubar-<version>.zip` from Releases, unzip it, and move `Menubar.app` to Applications. Releases are signed with a free Apple Development certificate and aren't notarized, so macOS blocks the first launch of a browser download. Open **System Settings › Privacy & Security** and click **Open Anyway**. This doesn't happen with `install.sh` or the in-app updater, because macOS doesn't quarantine files that `gh` or Menubar download.

**Permissions.** Menubar needs Accessibility, plus Screen Recording for item pictures, which is optional. You grant them in System Settings. They carry over to updates while releases are signed with the same certificate.

## Updates

**Where:**
- **About › Updates:** where Menubar stands, **Install and Restart** when a newer release is out, **Check Now**, and **Check every day**.
- **Check for Updates…** in Menubar's menu: checks, then offers the release with its notes.
- **The daily check** posts a notification once for each new release. Clicking it opens the same offer.

**What Install does:**
1. Downloads the zip through GitHub's API, with the GitHub CLI's sign-in.
2. Checks the zip against the checksum GitHub lists for it.
3. Checks the app in the zip. Its bundle ID and version must match the release, and it must be signed by the same developer as the running copy. It must meet the running copy's designated requirement, the same test macOS uses for permissions.
4. Moves the running copy to the Trash and puts the new one in its place.
5. Restarts with Thaw's own restart.

If any step fails, nothing is replaced and About shows why. A copy in the Trash can be put back to roll back.

**Needs:** the GitHub CLI, signed in to an account that can see the repository. Apps don't get the shell's PATH, so Menubar looks for `gh` in `~/.local/bin`, Homebrew's folders and Nix's. Menubar asks `gh` for the token on each check and doesn't store it. The update check is Menubar's only network call. It's listed on the Privacy page with its switch.

## Release

Commit your changes, then run:

```sh
Extras/release.sh 0.2.0
```

**What it does:**
1. Sets `MENUBAR_RELEASE_VERSION` in `Version.xcconfig` and commits it.
2. Builds Release, marked as a release build.
3. Checks the signature and the version.
4. Zips the app.
5. Tags `v0.2.0` and pushes the branch and the tag to `origin`, the public source repository.
6. Creates the GitHub release with the zip in the private releases repository. It refuses if that repository isn't private.
7. Tidies `build.noindex`: only this release's zip, notes and build log stay in `Releases/`, and Xcode's compilation cache is cleared once it's over 4 GB. The next build after that takes a few minutes longer.

The notes list the commits since the last release. To write your own instead, pass `--notes notes.md`.

`--dry-run` builds and zips, into `build.noindex/Releases/`, without committing, tagging or uploading anything. It tidies the folder the same way.

**Versions:**
- **Menubar's own version:** `0.2.0`, in `Version.xcconfig`, and `MenubarVersion` in the app's Info.plist. It's what the updater compares.
- **Thaw's version:** `MARKETING_VERSION` stays Thaw's, because Thaw's upgrade steps read it.
- **Tags:** Menubar's tags start with `v`; Thaw's don't.
- **Pre-releases:** a version with a suffix, such as `0.3.0-beta.1`, is published as a pre-release, which the updater doesn't offer.

**Local builds.** `Extras/build.sh` still builds and installs straight to `/Applications`. Those copies carry the last release's version and say "built on this Mac" in About. The updater offers the next release over them. After a good build it clears Xcode's compilation cache once it's over 4 GB, like a release does. The limit is `CACHE_LIMIT_GB` in `build-folder.sh`, which both scripts share.

## Why the builds are private

Release zips contain PlatformRuntimeKit, Thaw's closed `prk-bin` component. Its licence allows building and running modified builds yourself. Distributing a modified build that contains it needs Thaw's written permission. So the source repository is public and the builds stay in the private releases repository, unless Thaw grants that.

The source alone doesn't contain the binary: Swift Package Manager downloads it at build time. Anyone can clone the source and build Menubar for their own Mac, as the licence allows.
