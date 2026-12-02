# AGENTS.md

Notes for AI coding agents and the people using them, for **Menubar** — a
personal macOS menu bar manager built on [Thaw](https://github.com/thaw-app/Thaw).
Read this before changing anything.

## What Menubar is

Menubar is a personal fork of Thaw, for one person's own machine. Its source is
public, but it isn't the public Thaw app: its builds stay in a private releases
repository (see [Extras/README.md](Extras/README.md)), and it has no users to
support and no public contribution process. It keeps Thaw's menu bar engine and
adds its own desktop widgets — Service Status, Connection, Timeline, a
Visualizer, and **Encore**, a YouTube Music player — plus small tweaks to how
the bar looks and behaves.

Thaw does the hard part: on macOS 27 Apple's MenuBarAgent draws the menu bar and
items have no windows of their own, so hiding and ordering them goes through
PlatformRuntimeKit, a closed component linked as the prebuilt `prk-bin` package.

## The fork's shape

Everything Menubar adds lives under `Thaw/MenubarFork/`, and the app's identity
(name, bundle id `com.marcuslai.Menubar`, entitlements) is layered on through
`Extras/Menubar.xcconfig`. Thaw's own files are left as they are so its upstream
fixes can still be merged in. **When you change something, prefer the fork area;
don't churn upstream Thaw files unless the change truly belongs there.**

The desktop widgets are in `Thaw/MenubarFork/Desk/`. A widget is a `@MainActor`
class that hosts a SwiftUI view in a `DeskPanel`, with a `DeskCardKind` for its
saved place, wired into `MenubarDesk` and the Settings pane. Encore follows that
shape in `Thaw/MenubarFork/Encore/` (its UI-free parsers and crypto keep their
own lint style via a nested `.swiftlint.yml`).

## Start here

1. Check the branch and `git status --short`. Preserve existing edits — don't
   reset, stash or overwrite them to get a clean checkout.
2. Read any nearer `AGENTS.md`, then [Architecture](docs/ARCHITECTURE.md) for
   where things live and [Coding standards](docs/CODING_STANDARDS.md) for how to
   write the change. Read the affected code and tests before editing.
3. Keep the change small and about one thing. Explain the scope and how you'll
   check it. Ask when the expected behavior is unclear.
4. Use [Development](docs/DEVELOPMENT.md) for build and test commands.

## Build and run

You need macOS 27 and Xcode 27. Read the script before running it.

`./scripts/devrun.sh` builds, stops any running debug build, replaces the app in
`/Applications` and launches it. Ask before running it: it changes the real menu
bar. Don't run from Xcode's build folder — macOS 27 only treats a status item as
the app's when it's in `/Applications`.

Before the first launch, explain the permissions: Accessibility (read and
interact with menu bar items), Menu Bar Layout Access (read and update the saved
order), and Screen Recording (optional, for live item images). Let the person
grant or decline them.

## Working with the person

- Explain your plan and results in plain words; say what technical terms mean.
- Read the files you're about to change first. For a bug, change as few lines as
  you can and leave unrelated code alone. Don't turn a fix into a refactor.
- Ask before running anything that resets permissions or preferences, changes
  the live menu bar layout, or quits other apps. Use separate test data.
- Keep notes, plans and session logs out of the change.

## Checks to run

Run from the repository root unless a command says otherwise. Only the tools are
pinned (see `install-swiftformat.sh` / `install-swiftlint.sh`).

- **Swift code, `Package.swift`, the Xcode project or `scripts/`:**
  run `sh scripts/format.sh`, `sh scripts/lint.sh --strict` and the tests in
  [Development](docs/DEVELOPMENT.md). Run affected package tests too. A green
  Xcode build is not proof that lint passed.
- **Text the app shows:** change the English source strings and check the UI.
- **Documentation only:** no build or tests. Check relative paths, heading
  anchors and links, and verify commands and architecture claims against source.

Inspect the diff after formatting. Fix failing checks before you commit. Don't
disable tests, rules or checks to get a change through, and don't hide a failure
you didn't cause — report it. If a required tool or platform is unavailable, say
which check is blocked rather than claiming it passed.

## Versions and pins

Before you choose or change a version (Xcode, Swift, the deployment target, a CI
runner, an Action pin, a package), read what the repository pins now and check a
current official source. Don't go by memory. Tools that regenerate files can roll
pins back; read the diff and keep the newer pins.

## Commits

- Commit only when the person asks. If you're on the default branch, branch
  first.
- Don't credit yourself in the commit: no AI author and no `Co-authored-by` or
  similar trailer.
- Write the message from the actual diff. Never invent a test result or a macOS
  version you didn't test on.

## Reporting your work

Before you say you're done, read `git diff`. Then tell the person, in plain
words: what changed and why; which checks you ran and their results, and which
you skipped or couldn't run; and what still needs checking by hand on a live menu
bar, if anything.

Changes to app behavior or app text get a line in [CHANGELOG.md](CHANGELOG.md),
written for a reader, not a developer.

## Built on Thaw

Menubar is GPL-3.0, the same as Thaw, with the PlatformRuntimeKit linking
exception. Thaw is copyright © Toni Förster and contributors; keep their
copyright and the license in the files that carry them. Menubar's own files
carry Marcus Lai's copyright. Don't remove attribution or the license.
