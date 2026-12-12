<p align="center">
  <img src="docs/images/menubar-icon.svg" width="112" height="112" alt="Menubar's icon: a pentagon of five wedges, one violet and one red">
</p>

<h1 align="center">Menubar</h1>

<p align="center">
  A macOS menu bar manager with desktop widgets, built on <a href="https://github.com/thaw-app/Thaw">Thaw</a>.<br>
  Hide the menu bar items you don't need, and put your music, your services and your day on the desktop.
</p>

<p align="center">
  <a href="CHANGELOG.md"><img alt="Version" src="https://img.shields.io/github/v/tag/MarcusLai07/menubar?filter=v*&label=version&color=7F77DD"></a>
  <img alt="macOS 27" src="https://img.shields.io/badge/macOS-27-1f2328?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="Licence: GPL-3.0" src="https://img.shields.io/badge/licence-GPL--3.0-E24B4A"></a>
</p>

<p align="center">
  <a href="#in-the-menu-bar">In the menu bar</a> ·
  <a href="#on-the-desktop">On the desktop</a> ·
  <a href="#build-it-yourself">Build it yourself</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#built-on-thaw">Built on Thaw</a>
</p>

> [!NOTE]
> Menubar is a personal fork that I build for my own Mac. The source is public so
> you can read it and build it yourself, but there are no downloads and no
> support. For a supported menu bar manager, use [Thaw](https://www.getthaw.app).

## In the menu bar

Menubar keeps everything Thaw does, and adds a few things of its own.

- **Hide what you don't need.** Thaw's engine keeps the items you choose out of
  sight and brings them back with a click, a hover or a shortcut. Hidden items
  can also show in the Menubar Bar, a second bar under the menu bar, or be found
  by searching.
- **An icon that shows what's on.** Menubar's icon is a pentagon of five wedges.
  One glows violet while the Visualizer is on and one red while YouTube Music
  is, and its centre opens while your hidden items are shown.
- **Workspaces.** Your macOS desktops as tiles with their apps' icons. Click a
  tile to switch to that desktop, or right-click for every window by desktop.
- **Mic & Camera.** An orange dot while a microphone is in use and a green one
  while a camera is, and nothing when neither is.
- **The left side too.** Workspaces and Mic & Camera can sit after the app's
  menus on the left, at a distance you set for each display.
- **Themes** for the menu bar and Menubar's own items, from a gallery in
  Settings › Appearance.
- **Room by the notch.** When hidden items won't fit beside a MacBook's notch,
  Menubar can tuck some shown apps away while you look, so the hidden items
  appear in the menu bar itself.
- **Labels on spacers:** text, an emoji or an SF Symbol in the middle of a
  spacer.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme-hero-dark.jpeg">
  <img alt="Settings, open on the Layout page with the Visible, Hidden and Always-Hidden sections" src="docs/images/readme-hero-light.jpeg">
</picture>
<p align="center"><sub>Settings › Layout, shown here in Thaw. Menubar's Settings are Thaw's, with its own pages added.</sub></p>

## On the desktop

Widgets that sit on the desktop, behind your windows. Turn them on in
Settings › Desktop Widgets, then drag each one where you want it on each display.

| Widget | What it does |
| --- | --- |
| **YouTube Music** (Encore) | The same home, search, library and playlists as music.youtube.com, with a large now-playing view, lyrics, an Up next you can reorder and the website's right-click menus. It keeps playing while your windows cover it. Sign in by importing your default browser's sign-in, or with Google in a window. |
| **Service Status** | Whether the services you pick are up, from their status pages. |
| **Connection** | Is it you or the internet: your router, DNS and a reachability check, step by step. |
| **Timeline** | Today's calendar down one edge of a display. |
| **Visualizer** | Live bars for whatever your Mac is playing, in the menu bar or on the desktop. It rests while nothing plays. |
| **Aurora** | Ribbons of light that follow the bass, the mids and the highs: behind your windows, while you're away, or on the lock screen. |
| **Live wallpaper** | A video of your own as the wallpaper on every display. It can also be the lock screen and the screen saver. |

**Edit Widgets** moves and resizes them on the desktop, and each widget can have
a look of its own, such as how see-through it is and an accent colour. Menubar
remembers a layout for every set of displays it has seen,
such as your laptop with the monitor at work and with the one at home.

## Build it yourself

You need a Mac with **macOS 27** and **Xcode 27**. Clone the repository, then
build and install Menubar with:

```sh
git clone https://github.com/MarcusLai07/menubar.git
cd menubar
./scripts/devrun.sh
```

The script builds Menubar, quits a copy that's running, installs it as
`/Applications/Menubar.app` and opens it. It has to run from Applications:
macOS 27 only treats a menu bar item as the app's when the app is there.

When it first opens, Menubar asks for these permissions:

| Permission | What it's for |
| --- | --- |
| Accessibility | Reading and clicking menu bar items |
| Menu Bar Layout Access | Reading the one file where macOS 27 keeps the menu bar's order, so items move into place without moving your pointer |
| Screen Recording (optional) | Pictures of your hidden items |

[Permissions](docs/PERMISSIONS.md) explains each one, written for Thaw. Without
my Apple developer team, the script signs the app on your Mac instead, so macOS
may ask for the permissions again after each rebuild.

**Updating.** The in-app updater reads my private releases, so it can't update a
copy you built. Pull and run `./scripts/devrun.sh` again instead.

**Removing it.** Settings › About has **Uninstall Menubar…**, which shows what
it removes and moves it to the Trash.

## Privacy

Menubar has no accounts, analytics or tracking. Settings › Privacy lists
everything it contacts:

- **Updates:** a daily check of my private releases on GitHub, through the
  GitHub CLI. A copy you built can't see them, so you can switch off
  **Check every day** in Settings › About.
- **YouTube Music,** while it's on: the music.youtube.com page that plays the
  audio, YouTube Music's web API, YouTube's image servers for cover art, and
  Google's sign-in page when you sign in.
- **Service Status,** while it's on: the status pages of the services you pick.
- **Connection,** while it's on: your router, DNS and a reachability check.

## For developers

Everything Menubar adds lives in [`Thaw/MenubarFork/`](Thaw/MenubarFork), and its
identity (name, bundle ID and entitlements) is layered over Thaw's Xcode project
through [`Extras/Menubar.xcconfig`](Extras/Menubar.xcconfig). Thaw's own files
stay as they are, so its upstream fixes can still be merged in.

- [AGENTS.md](AGENTS.md): how to work in this repository.
- [Development](docs/DEVELOPMENT.md): build and test commands.
- [Architecture](docs/ARCHITECTURE.md): where Thaw's parts live.
- [Releases](Extras/README.md): how Menubar's own builds are made and why
  they're private.
- [Changelog](CHANGELOG.md): what changed in each version.

## Built on Thaw

Menubar is a fork of [Thaw](https://github.com/thaw-app/Thaw) by Toni Förster and
contributors. Thaw does the hard part, hiding, ordering and styling the menu bar
on macOS, and Menubar builds its extras on top. All credit for the menu bar
engine is theirs. See [CREDITS.md](CREDITS.md) for everyone Thaw thanks.

**Why there are no downloads.** A build contains Thaw's PlatformRuntimeKit, a
closed component whose licence needs Thaw's written permission before a modified
app can be handed out. The source doesn't contain it: Swift Package Manager
downloads it when you build.

## Licence

Menubar is licensed under the [GPL-3.0 licence](LICENSE), the same as Thaw, with
the [PlatformRuntimeKit linking exception](LICENSE-EXCEPTION). Thaw is
copyright © Toni Förster and contributors; Menubar's own additions are
copyright © 2026 Marcus Lai.
