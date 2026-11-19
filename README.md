# Menubar

Menubar is a private macOS menu bar manager, built for my own machine on top of
[Thaw](https://github.com/thaw-app/Thaw). It hides the menu bar items I don't
need and brings them back on demand, and adds a set of desktop widgets Thaw
doesn't ship — including a YouTube Music player.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme-hero-dark.jpeg">
  <img alt="Menubar settings" src="docs/images/readme-hero-light.jpeg">
</picture>

This is a personal fork, not the public Thaw app. It isn't distributed, has no
releases or support, and tracks Thaw upstream so its fixes can be merged in. For
the real, supported menu bar manager, use [Thaw](https://www.getthaw.app).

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
Xcode project through `Extras/Menubar.xcconfig`. Build and run the debug app with:

```sh
./scripts/devrun.sh
```

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the full build and test
commands, and [AGENTS.md](AGENTS.md) for how to work in this repository.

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
