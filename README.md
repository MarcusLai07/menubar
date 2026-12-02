# Menubar

Menubar is a personal macOS menu bar manager, built for my own machine on top of
[Thaw](https://github.com/thaw-app/Thaw). It hides the menu bar items I don't
need and brings them back on demand, and adds a set of desktop widgets Thaw
doesn't ship — including a YouTube Music player.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme-hero-dark.jpeg">
  <img alt="Menubar settings" src="docs/images/readme-hero-light.jpeg">
</picture>

This is a personal fork, not the public Thaw app. Its source is public so you can
build it for your own Mac, but there are no downloads: a build contains Thaw's
PlatformRuntimeKit, whose licence needs Thaw's permission to hand out a modified
app. There's no support, and it tracks Thaw upstream so its fixes can be merged
in. For the real, supported menu bar manager, use [Thaw](https://www.getthaw.app).

## Desktop widgets

Menubar draws its own widgets on the desktop, behind your windows, each one
placed per display and movable:

- **Encore** — a YouTube Music player showing the same home, search, library and
  playlists as music.youtube.com, with a large now-playing view and lyrics. It
  keeps a hidden YouTube Music page alive to play the audio (Premium audio only
  plays in YouTube's own player) and to borrow the browser's request identity, so
  what it shows matches the website instead of going stale. Sign in by importing
  the cookies from your default browser, or with Google in a window. Resize it to
  taste; the music keeps playing while it's covered by your windows.
- **Service Status** — whether the services you pick are up, from their status pages.
- **Connection** — is it you or the internet: router, DNS and a reachability check.
- **Timeline** — today's calendar down one edge of a display.
- **Visualizer** — live bars for whatever your Mac is playing.

Turn them on in Settings › Desktop Widgets.

## Build

Menubar layers its own identity (name, bundle id, entitlements) over Thaw's
Xcode project through `Extras/Menubar.xcconfig`. You need macOS 27 and Xcode 27.
Clone the repository, then build and install it with:

```sh
./scripts/devrun.sh
```

It builds Menubar, quits any copy that's running, and installs it as
`/Applications/Menubar.app` (macOS 27 only treats a menu bar item as the app's
when it runs from Applications). Without my Apple developer team it signs the app
locally instead, so macOS may ask for the permissions again after each rebuild:
Accessibility, Menu Bar Layout Access, and Screen Recording (optional, for item
pictures).

The in-app updater reads my private releases, so it can't update a copy you
built. Pull and run `./scripts/devrun.sh` again instead.

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the full build and test
commands, [Extras/README.md](Extras/README.md) for how releases work, and
[AGENTS.md](AGENTS.md) for how to work in this repository.

## Built on Thaw

Menubar is a fork of [Thaw](https://github.com/thaw-app/Thaw) by Toni Förster and
contributors. Thaw does the hard part — hiding, ordering and styling the menu bar
on macOS — and Menubar builds its extras on top. All credit for the menu bar
engine is theirs.

## License

Menubar is licensed under the [GPL-3.0 license](LICENSE), the same as Thaw, with
the [PlatformRuntimeKit linking exception](LICENSE-EXCEPTION). Thaw is
copyright © Toni Förster and contributors; Menubar's own additions are
copyright © 2026 Marcus Lai.
