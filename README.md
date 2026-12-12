<div align="center">

<img src="docs/images/menubar-icon.svg" width="112" alt="">

# Menubar

**A Mac menu bar manager with desktop widgets, built on [Thaw](https://github.com/thaw-app/Thaw).**<br>
Hide the menu bar items you don't need, and find them again in a click.<br>
Put your music, your day, your connection and an audio visualizer on the desktop.

[![Version](https://img.shields.io/github/v/tag/MarcusLai07/menubar?filter=v*&style=flat-square&label=version&color=7F77DD)](CHANGELOG.md)
[![macOS 27](https://img.shields.io/badge/macOS-27-4c4c4c?style=flat-square&logo=apple&logoColor=white)](#build-it-yourself)
[![Swift 6](https://img.shields.io/badge/Swift-6-4c4c4c?style=flat-square&logo=swift&logoColor=white)](docs/DEVELOPMENT.md)
[![Licence: GPL-3.0](https://img.shields.io/badge/licence-GPL--3.0-4c4c4c?style=flat-square)](LICENSE)

<br>

<img src="docs/images/readme-desktop.png" width="900" alt="Menubar's desktop widgets on a laptop display: the Aurora's violet ribbons behind everything, the Timeline down the left edge with a sample day, the Visualizer's bars, and the Connection card in the corner">

<sub>Drawn by Menubar's own code. The calendar is a sample day.</sub>

</div>

> [!NOTE]
> Menubar is a personal fork that I build for my own Mac. The source is public so
> you can read it and build it yourself, but there are no downloads and no
> support. For a supported menu bar manager, use [Thaw](https://www.getthaw.app).

## On the desktop

Widgets that sit on the desktop, behind your windows. Turn them on in
**Settings › Desktop Widgets**, then drag each one where you want it on each display.

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/images/widget-aurora.png" alt="The Aurora in its ocean colours: teal and blue ribbons of light over a dark sky">
<br><b>Aurora.</b> Ribbons of light that follow the bass, the mids and the highs. Behind your windows, across the display while you're away, or on the lock screen. It fades out while nothing plays.
</td>
<td width="50%" valign="top">
<img src="docs/images/widget-visualizer.png" alt="The Visualizer's bars and wave in violet, with peaks above the bars and a reflection below">
<br><b>Visualizer.</b> Live bars, a ring or a wave for whatever your Mac is playing, on the desktop or in the menu bar. It rests while nothing plays.
</td>
</tr>
<tr>
<td valign="top">
<img src="docs/images/widget-timeline.png" alt="The Timeline down the left edge of a display: a sample day from a morning run to a design review, with a line at 13:05">
<br><b>Timeline.</b> Today's calendar down one edge of a display, from every account in your Mac's calendars. A line marks now, beside how long is left and how long until the next event.
</td>
<td valign="top">
<img src="docs/images/widget-connection.png" alt="The Connection card: online, 64 ms to the internet, with Wi-Fi, router, DNS and internet each marked green">
<br><b>Connection.</b> Is it you or the internet? Your Wi-Fi, your router, DNS and a reachability check, step by step, with how fast each one answers.
</td>
</tr>
</table>

And three more:

- **YouTube Music** (Encore). The same home, search, library and playlists as
  music.youtube.com, with a large now-playing view, lyrics, an Up next you can
  reorder and the website's right-click menus. It keeps playing while your
  windows cover it. Sign in by importing your default browser's sign-in, or
  with Google in a window.
- **Service Status.** Whether the services you pick are up, from their status pages.
- **Live wallpaper.** A video of your own as the wallpaper on every display. It
  can also be the lock screen and the screen saver.

<details>
<summary><b>Moving them, styling them, and a layout for each place</b></summary>

<br>

**Edit Widgets** moves and resizes them on the desktop, and each widget can have
a look of its own, such as how see-through it is and an accent colour.

Menubar remembers a layout for every set of displays it has seen, such as your
laptop with the monitor at work and with the one at home. Plug one in and the
widgets go back to where you left them with it.

</details>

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

<details>
<summary><b>Everything else in the menu bar</b></summary>

<br>

- **The left side too.** Workspaces and Mic & Camera can sit after the app's
  menus on the left, at a distance you set for each display.
- **Themes** for the menu bar and Menubar's own items, from a gallery in
  **Settings › Appearance**.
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

</details>

## Quiet when you're not looking

Widgets that sit on the desktop all day shouldn't cost much while you work.

- **Covered, they stop.** The cards, the Visualizer and the Aurora stop drawing
  and checking while your windows cover them, and catch up when they're seen
  again. YouTube Music keeps playing.
- **Silent, they rest.** The Visualizer and the Aurora rest after 10 seconds
  without sound, and the Aurora draws at 30 frames a second.
- **They wait for changes.** Workspaces updates when your desktops or apps
  change instead of on a timer, the Timeline reads your calendars when they
  change, and Connection checks every two minutes once all is well.
- **YouTube Music lets go.** Its hidden page unloads after ten minutes with
  nothing playing.
- **Asleep, they sleep.** Workspaces, the Visualizer, the Aurora and the live
  wallpaper rest while your displays sleep, and the live wallpaper pauses on
  the lock screen and in Low Power Mode too.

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

<details>
<summary><b>Updating and removing it</b></summary>

<br>

**Updating.** The in-app updater reads my private releases, so it can't update a
copy you built. Pull and run `./scripts/devrun.sh` again instead.

**Removing it.** **Settings › About** has **Uninstall Menubar…**, which shows
what it removes and moves it to the Trash.

</details>

## Privacy

Menubar has no accounts, analytics or tracking. **Settings › Privacy** lists
everything it contacts:

- **Updates:** a daily check of my private releases on GitHub, through the
  GitHub CLI. A copy you built can't see them, so you can switch off
  **Check every day** in **Settings › About**.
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

<details>
<summary><b>Where to read next</b></summary>

<br>

| Document | What's in it |
| --- | --- |
| [AGENTS.md](AGENTS.md) | How to work in this repository |
| [Development](docs/DEVELOPMENT.md) | Build and test commands |
| [Architecture](docs/ARCHITECTURE.md) | Where Thaw's parts live |
| [Releases](Extras/README.md) | How Menubar's own builds are made, and why they're private |
| [Changelog](CHANGELOG.md) | What changed in each version |

</details>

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
