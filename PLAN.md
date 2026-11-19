# Menu bar app: v1 plan

Working name **Menubar**. Name and bundle ID are still open.

The goal is one Mac app that manages the real macOS menu bar the way Bartender does. On top of that it adds StableBar's strengths: desktops you can see and switch, themes, and a few widgets of our own.

Drafted 2026-11-17 from the picks on the "Pick your menu bar" page (claude.ai artifact `XxmZydUEc176BPQdXMJiCh`).

## Decisions so far

| Decision | Choice | Why |
|---|---|---|
| Architecture | **Manager**: the real macOS menu bar stays visible. There is no permanent extra bar and no replacement bar. | All 39 Wants work inside the real bar. Every "hide the macOS bar" feature was skipped, so StableBar's macOS 27.2 panel bug can't happen here. |
| Base | **Fork Thaw** ([thaw-app/Thaw](https://github.com/thaw-app/Thaw), GPL-3.0, Swift/SwiftUI, an Ice fork with 12.8k stars) | Thaw already maintains the fragile core: hiding, the second bar and layout. Thaw 3 targets macOS 27 and is in beta. We merge upstream fixes only when we choose to. |
| Desktops | **macOS desktops** (changed 2026-11-17; AeroSpace was tried first) | AeroSpace's workspaces sat beside macOS desktops instead of replacing them, which didn't match how Marcus uses Mission Control. |

The "second bar" you picked is the on-demand bar of hidden items (Bartender Bar / Thaw Bar). It only appears when called up. The permanent bar under the menu bar was a Skip, and that is consistent with this.

**GPL-3.0:** if the app is ever shared, it has to stay open source under GPL-3.0. StableBar's code is MIT, which is compatible, so we can copy from it with credit.

**Thaw's macOS 27 core is closed.** On macOS 27, Apple's MenuBarAgent draws the menu bar. Thaw 3 hides and orders items through PlatformRuntimeKit, a prebuilt binary (`prk-bin` 1.2.12) under its own licence.
- **Allowed:** building modified Thaw source for personal use.
- **Not allowed:** taking the binary apart, or using it outside Thaw-based apps.
- **Needs written permission:** handing a modified build to anyone else.
- **Later:** each version turns GPL a year after release.

For us this means:
- personal use is fine;
- if a Thaw macOS update breaks hiding, only the Thaw team can fix it, so we take their PlatformRuntimeKit updates;
- we can't use the name "Thaw" (the licence gives no trademark rights).

## Your picks

There are 39 Wants. Their effort adds up to 77 points (Easy 1, Medium 2, Hard 3), and 16 are fragile.

| Area | Wants | Effort |
|---|---|---|
| Hide and show | Hidden and Always Hidden sections · Choose where new items land · Hide system items too · Reveal on click or hover · Make room when revealing · Beat the notch · Show an item when its icon changes | 13 |
| Second bar | Second bar under the menu bar · Live pictures of items · Open a copy's real menu or panel | 8 |
| Arrange | Layout editor · Reorder items · Tighter spacing · Spacers and labels · Keep the order after a restart | 9 |
| Desktops | Desktops with their apps · Click to switch desktop · Click an icon to focus its window · Each display's own desktops · AeroSpace and yabai · Drag a window to another desktop · Badges and magnify | 16 |
| Look | Menu bar styles · Follow light and dark mode · A style per desktop · Theme gallery · Colour tokens · Save and share a theme · Liquid Glass · Motion | 14 |
| Widgets | Mic and camera lights · Coding agent status · Claude Usage and Planner built in · Overflow button | 8 |
| The app | Settings window · First-run setup · Open at login · Clean uninstaller · Diagnostics | 9 |

**Overflow button:** on the page this sat with the extra-bar features. Here it means that our own items (the desktop strip and the widgets) fold behind a ⋯ when the bar runs out of room. That matters next to the notch on this MacBook.

**Maybe (9), after v1:** Every item in one popup · Second bar at the pointer · Back up and restore settings · Command bar · A bar per display · Keep notifications clear · Edit the bar in place · Config file · Auto-updates. A few of these may come free with Thaw (search, the second bar at the pointer, copying settings files); Phase 0 will show which.

**Skipped, but Thaw has them anyway:** groups, hotkeys, profiles (= presets), triggers (= automations), `thaw://` links, Zen mode (= clear-the-bar hotkey). We keep them, because ripping them out would make upstream merges harder. They can be left off in Settings.

## Phase 0 results (2026-11-17)

**The build:** Thaw `3.0.0-beta.6`, built as **Menubar** (`com.marcuslai.Menubar`) and installed at `/Applications/Menubar.app`.
- It's signed by the free team `P7DV5ZUK9A` with no provisioning profile, so it never expires.
- Updates are switched off with `#if MENUBAR` in `Constants.supportsSparkleUpdates`.
- The App Group entitlement is dropped, so the Control Center controls show as off.
- Build it with `Extras/build.sh` (`--launch` to start it).
- Thaw files touched:
  - `Thaw.xcodeproj`: 12 lines turned into switches that default to Thaw's values.
  - `Thaw/Utilities/Constants.swift`: the updater switch.
  - Three places that assumed the app ID starts with `com.stonerl.Thaw`. Each now also accepts our ID, and a normal Thaw build is unchanged:
    - `CaptureService.serviceName`: without this the item-pictures helper was never found and Layout loaded empty;
    - `ScreenCapture+Hosting.isOwnMenuBarSurface`: the wallpaper tint;
    - `PositionStoreHygiene`.
- **First launch done (2026-11-17):** permissions granted and hiding works.
  - The Input menu replacement works, but Apple's original kept showing until its process was restarted (`killall TextInputMenuAgent`).
  - Not fixed yet: `SingleInstanceRule` still only spots other copies under Thaw's ID, and the helper apps are still named "Thaw …".
- **Not launched yet.** First launch asks for:
  - Accessibility;
  - Menu Bar Layout Access, where you pick the one file macOS 27 keeps the bar order in (Full Disk Access is offered only if you decline);
  - Screen Recording, which is optional and gives item pictures and the wallpaper tint.

**What Thaw already does for your 39 Wants:** 19 covered, 5 partly, 1 not checked, 14 left to build. Roughly 40 of the 77 effort points remain. Thaw covers 11 of the 16 fragile Wants, in full or in part.

| | Wants |
|---|---|
| Covered | Hidden and Always Hidden · where new items land · hide system items · reveal on click/hover (plus scroll; re-hide by time, focus or smart) · beat the notch · show an item when its icon changes (switched on per item) · second bar · pictures of items (hidden items show a snapshot from when they were last visible, not a live feed) · open the real menu or panel · layout editor · reorder · spacing · keep the order · menu bar styles (tint, gradient, full/split/notch shapes, border, shadow) · follow light/dark · Liquid Glass · settings window · first-run setup · open at login |
| Partly | Make room when revealing (only hides app menus, or sends overflow to the second bar) · spacers (width and colour, no text/emoji/symbol labels) · a style per desktop (per macOS Space, but AeroSpace keeps everything in one Space, see below) · save and share a theme (profiles export with their look, but there's no theme file of its own) · diagnostics (logs and repair tools, no crash list or health view) |
| Not checked | Motion |
| To build | All 7 desktop Wants · mic and camera lights · coding agent status · Claude Usage and Planner · overflow button · theme gallery · colour tokens · one-step uninstaller |

**Maybes that came free:** the second bar at the pointer, and back up and restore (profile export plus layout backups). Search, per-display layouts and hand-editing the settings file are partly there.

**Findings that change the design:**
- **On macOS 27 items hide per app.** An item drawn by Menubar itself hides together with Menubar. To let the desktop strip and each widget hide and move on their own, each needs its own small helper app inside the bundle. Thaw already does this for its stand-ins for Apple's items (`packages/ThawExtras`, `scripts/assemble-extra-helper.sh`), and we copy that pattern.
- **AeroSpace keeps every workspace in one macOS Space.** So Thaw's per-Space look and per-Space profiles never fire when you switch workspaces. Our desktops code tells Thaw's appearance which look to use on each AeroSpace workspace change.
- **Thaw's look is stored as literal colours** (light, dark and static sets in `MenuBarAppearanceConfigurationV2`). There are no named tokens, so our theme layer owns the tokens and writes the colours into Thaw's configuration whenever the theme or appearance changes.
- **Settings panes:** add one `.menubar` case in three of Thaw's files and route it to our own pane host, which holds our tabs.
- **Where our Swift code goes:** `Thaw/` is a synchronized folder, so a new `Thaw/MenubarFork/` folder compiles without any project file edits (not `Thaw/Menubar/`: this Mac's disk ignores letter case, so that would merge into Thaw's own `Thaw/MenuBar/`). Our Swift code lives there, and `Extras/` keeps the build settings and scripts.

## How it fits together

- **Thaw's code is the core.** It keeps doing sections, the second bar, layout, spacing and the menu bar restyle.
- **Our code lives in its own folders, separate from Thaw's:** Swift goes in `Thaw/MenubarFork/`, and build settings and scripts go in `Extras/`. We change as few Thaw files as possible: one hook to register our settings tabs and items, and one to hand our theme to its restyle. Upstream merges stay small.
- **Desktops** show as one menu bar item of our own, so Thaw can hide and reorder it like any other item. It shows a numbered tile per AeroSpace workspace with its apps' icons, and the current one highlighted.
  - Data comes from the `aerospace` CLI: list workspaces per monitor, list windows per workspace, switch workspace, and move a window to a workspace.
  - Changes reach us through AeroSpace's workspace-change hook, so there is no polling.
  - Window titles and Dock badges come through Accessibility, so desktops need no Screen Recording.
  - Near the notch there is a compact mode: numbers only, with icons only on the current workspace.
- **Themes** sit on top of Thaw's menu bar restyle.
  - A theme is a set of colour tokens (light and dark pairs, plus gradients) saved as a JSON file. That makes "save and share" just a file.
  - Thaw's bar background, the desktop strip and our widgets all use the same tokens.
  - The gallery ships ready-made palettes such as Catppuccin, Nord and Gruvbox.
  - A per-desktop style is keyed by AeroSpace workspace.
  - Liquid Glass uses macOS 26's glass view, and motion follows Reduce Motion.
- **Widgets:**
  - Mic and camera lights use macOS's "device is running somewhere" flags for audio and camera devices.
  - Coding agent status comes from Claude Code hooks (and Codex's notify setting) writing a small status file that we watch.
  - Claude Usage and Planner: we draw their numbers ourselves. How we read their data is still open (see below).

## Signing and permissions

- It is signed by the free Personal Team (`P7DV5ZUK9A`), not sandboxed, with bundle ID prefix `com.marcuslai`. The bundle ID must differ from Thaw's, so the two don't share permissions or settings.
- **No App Group means no provisioning profile, so no 7-day expiry**, the same as Bonsai. If it joins Claude Usage's or Planner's App Group, it gets a 7-day profile and has to be added to the `APPS` list in the DevSigningRefresh job.
- Thaw's built-in updater gets switched off. Without a paid Developer ID it can't be used, and it would replace our build with upstream's. Menubar has an updater of its own instead, reading its own releases (phase 7).
- It needs **Accessibility**, and **Screen Recording** for live pictures of items and for spotting icon changes. You grant these yourself in System Settings.
- Run only one menu bar manager at a time. Two of them will fight over the item positions.

## Phases

0. **Fork and baseline:** done; see Phase 0 results.
   - Our work is on the local `menubar` branch (one commit for Phase 0, one for Phase 1). `main` stays at Thaw's `3.0.0-beta.6`, and `upstream` points at thaw-app/Thaw. Nothing is pushed. A GitHub fork is public, so ask which account to use (marcusadspert or MarcusLai07) before making one.
1. **Core gaps:**
   - **Spacer labels: done (2026-11-17).**
     - A spacer can show text, an emoji or an SF Symbol, and widens to fit.
     - Code: `MenuBarSpacerManager.swift` (the model, with a `label` field old spacers decode without), plus `SpacerLabelControls.swift` beside the existing width and colour controls in Settings → Layout → Spacers.
     - Tests: `MenuBarSpacerLabelTests`.
   - **Widget helpers: done (2026-11-17).**
     - Eight helper bundles, `<app id>.extra.widget1…8`, built by `scripts/wrap-extra-helpers.sh`. Each one hides and moves on its own.
     - A feature calls `MenubarFork.widgets.claim("name") { event in … }`, then `update(widget, snapshot:, image:)` with a title, SF Symbol, picture (up to 22 pt high) and optional menu. It gets clicks (with the x position across the item) and menu choices back.
     - The app writes `widgetN.json`/`.png` to `~/Library/Application Support/com.marcuslai.Menubar/StandIns/` and posts a distributed notification. The helper (`MenubarWidget.swift` in `packages/ThawExtras`) draws it.
     - A feature keeps its widget number for good, so its place in the bar is kept. A new widget is placed right after Menubar's icon.
     - Hidden check: `defaults write com.marcuslai.Menubar MenubarWidgetDemo -bool true`, then relaunch. Its right-click menu has "Remove the demo".
     - Tests: `MenubarWidgetChannelTests`, and `MenubarWidgetSnapshotTests` in the helper package.
     - Upstream's development branch adds a similar helper for its own Space indicator (commit `9a0482f8`). Ours stays separate, so the two merge side by side.
   - **Make room when revealing: done and verified live (2026-11-17).**
     - When a reveal won't fit, `MakeRoom` (`Thaw/MenubarFork/MakeRoom/`) conceals shown apps for that reveal only, using `concealItemTemporarily`. The reveal then goes inline instead of to the second bar.
     - Shown items come back when the reveal ends, or after 2 s if it never starts.
     - What it picks (pure and tested in `MakeRoomPlanTests`):
       - whole apps, leftmost first, until the shortfall plus 8 pt is free;
       - never Apple's items (one bundle draws the clock, Control Center and more), never Menubar's own, and never an app that also has a hidden item;
       - if not enough can go, nothing is concealed and the second bar opens as before.
     - Hook: one existing line in `MenuBarSection.show` (the overflow check). Switch: Settings → General → Menu bar behavior → "Make room when showing hidden items" (`MenubarMakeRoomWhenRevealing`).
     - Checked live: on the laptop screen a reveal hid Claude Usage (21 pt short), showed all 10 hidden items inline, and brought Claude Usage back when they hid. On the external monitor everything fits, so it correctly stays out of the way.
   - **How we build and check:**
     - `Extras/build.sh` restarts Menubar when it was running.
     - Strict lint: `sh scripts/lint.sh --strict`.
     - App tests: `xcodebuild test … DISABLE_DIAMOND_PROBLEM_DIAGNOSTIC=YES` plus CI's unsigned flags; see `.github/workflows/ci.yml`.
     - Files Thaw's lint already records as too long must keep their line counts. The one exception so far is the app delegate's recorded body length, bumped from 372 to 373 in `.swiftlint.baseline` for the start-up hook.
     - Don't run the Homebrew SwiftFormat (0.64.7) over whole files: it reformats lines Thaw formats differently.
2. **Desktops: macOS desktops, first cut built (2026-11-17).** AeroSpace was tried and dropped the same day. It runs its own workspaces beside macOS desktops, can't see windows on other macOS desktops, and tiled everything when its config failed to load. Marcus thinks in Mission Control desktops, so the strip follows those.
   - Code: `Thaw/MenubarFork/Desktops/`. Settings → General → Desktops (`menubarDesktopsEnabled`, on by default).
   - **Reading:**
     - Uses Thaw's own private window-server wrappers in `Bridging`: `getManagedSpaces`, `isSpaceFullscreen`, `getCurrentSpaceID(for:)` and `getSpaceList(for:)`.
     - Each ordinary app window (from the `CGWindowList` "all windows" list) is assigned to its desktop.
     - Desktops are numbered across displays as Mission Control does. Full-screen spaces get no number.
   - **Switching:**
     - A tile presses macOS's own "Switch to Desktop N" shortcut, read from `com.apple.symbolichotkeys` (hotkeys 118–133). Those start off, so Settings and the strip's menu point to Keyboard Shortcuts.
     - If a desktop's shortcut is off, the tile opens Mission Control instead.
     - A click anywhere on a desktop's tile, icons included, switches to it (changed on Marcus's feedback). A full-screen tile activates its app.
     - Menubar can set the shortcuts up itself (Set Up Shortcuts in Settings, or in the strip's menu) on ⌃⌥⌘ plus a number, so a browser keeps ⌃1–⌃4. It writes `com.apple.symbolichotkeys` and applies the change with `activateSettings -u`, keeping any desktop shortcut the person set and every other hotkey. "Set up new desktops automatically" is opt-in.
     - Marcus set them up on 2026-11-17: Desktops 1–4 are on ⌃⌥⌘1–4. The shortcut list offered four entries, which confirms desktops are numbered across displays.
   - **The strip:** a widget drawn as tiles (desktop number plus up to four app icons). The desktop showing on each display is filled in, and displays are split by a divider.
   - **The menu:** a right-click lists windows by desktop (titles need Screen Recording), plus Open Mission Control.
   - **Updates:** on Space changes, app launch/quit/activate, and every 3 s.
   - **Widget tiles:** helpers draw a row of tiles (`segments` in the snapshot, in the menu bar's own light or dark colours) and report the tile and icon clicked. A right-click opens the widget's menu.
   - Checked: the tiles matched Mission Control on 2026-11-17 (three desktops on the W270, one on the laptop). 23 app tests and 16 helper tests pass.
   - **Verified live (2026-11-17):** each tile switches to its own desktop.
   - **macOS 27 click quirk:** a status item's click reaches its app as if at the button's centre (`locationInWindow` is always the middle), so the helper places tile clicks by `NSEvent.mouseLocation` against the button's on-screen frame.
     - On another display's menu bar, the mirrored item is assumed to sit the same distance from that display's right edge.
     - Laptop-screen clicks haven't been confirmed separately.
   - **Still to do:** badges and magnify, and showing each display only its own desktops. Moving a window to another desktop has no clean public route (Mission Control's drag still works).
   - AeroSpace was uninstalled by Marcus on 2026-11-17 (`brew uninstall --cask aerospace`). `~/.aerospace.toml` and its Accessibility entry may still be around.
3. **Themes: first cut built (2026-11-17).** Code: `Thaw/MenubarFork/Themes/`. The gallery sits at the top of Settings → Appearance (`MenuBarAppearanceSettingsPane` wraps it above Thaw's editor).
   - **Theme file (`.menubartheme`, JSON, `format: "menubar-theme"`):**
     - light and dark tokens: `bar` (one colour, or a gradient's stops), `barOpacity`, `border`, `accent` (selected tiles), `tile`, `text`;
     - optional `glass` (regular, clear, liquid, dynamic).
   - **Applying:**
     - Writes the bar tint and border into Thaw's light and dark partial configurations, and turns on follow-light/dark (`isDynamic`). The shape, shadow and margins stay the person's.
     - "Only this desktop" uses Thaw's per-desktop override (`saveOverrideForActiveSpace`).
     - "Default" restores Thaw's own look and plain tiles.
   - **Tile colours:** Menubar's own tiles (the desktops strip) take accent, tile and text colours from the theme, sent in the widget snapshot (`colors`, light and dark hex). The helper picks by the menu bar's appearance, and the text on the accent is black or white for WCAG contrast.
   - **Gallery:** Default, Catppuccin, Nord, Gruvbox, Tokyo Night, Rosé Pine, Solarized, Sunset (gradient) and Clear Glass (Liquid Glass).
   - **Save and share:** Save Theme… writes the current look as a theme file, and Open Theme… applies one.
   - Tests: `MenubarThemeTests` (6). 32 app tests and 14 helper tests pass.
   - **Not done yet:**
     - **Motion:** its pick was about popups, which were skipped. Left out unless Marcus wants it.
     - **Cycling themes live.**
   - **Checked live (2026-11-17):** Marcus tried themes and said they look good.
4. **Widgets: built (2026-11-17), scope changed the same day.**
   - **Mic and camera lights** (`Thaw/MenubarFork/Lights/`):
     - An orange dot while any microphone is in use and a green one for a camera, read from the devices' "running somewhere" flags through CoreAudio and CoreMediaIO property listeners (no polling).
     - The widget hides itself when neither is in use (`hidden` in the widget snapshot). Clicking it offers the Microphone and Camera privacy settings.
     - Switch: Settings → Extras → Widgets (`menubarLightsEnabled`).
   - **Overflow:** Thaw already folds whole items that don't fit (hidden section, second bar, make room). So "overflow" here folds the desktops strip's app icons away, leaving the numbers, when the full strip wouldn't fit beside the other shown items. It measures the full width, so it can't oscillate.
   - **Dropped:** Claude Usage and Planner built in. Their own items already work in the real bar with their panels, so building them in would duplicate them, and reading their data would bring back the 7-day signing refresh or a cross-app prompt.
   - **Deferred:** coding agent status (Claude Code hooks, Codex notify). Marcus asked to be reminded after Phase 5.
   - **Fixed (2026-11-17):** the desktops helper ran a core at 95%, because redrawing on every appearance report made the button report again. It now redraws only on a real light/dark switch, and skips redraws when tiles and colours are unchanged. Measured at 0.2% of a core, and Menubar at about 1.4%, mostly Thaw's own tracking.
5. **The app: built (2026-11-17).** Code: `Thaw/MenubarFork/Settings/`.
   - **Settings → Extras**, a page of our own:
     - holds Desktops, Widgets, Hidden items (make room), Setup, Diagnostics and Uninstall; themes stay in Appearance;
     - registered with one case in `SettingsNavigationIdentifier`, one entry in `SettingsSidebarPaneList` and a line-neutral case in `SettingsView`;
     - General is back to Thaw's own file;
     - two of Thaw's sidebar tests (`UXRefreshNavigationTests`) were updated for the new page.
   - **Welcome:** shown once after Thaw's onboarding (`menubarSetupVersion`). It covers desktop shortcuts, the lights and a theme, and can be reopened from Extras.
   - **Diagnostics:** each widget's helper (running, hidden, last update), desktops and their shortcuts, theme, make room, mic and camera, and crash reports from the last 7 days. Copy Diagnostics puts it all on the clipboard.
   - **Uninstaller:** shows the list first, then:
     - quits the helpers and removes Open at Login;
     - turns off only the ⌃⌥⌘ desktop shortcuts Menubar set up;
     - empties its preference domains, resets its Privacy & Security permissions (`tccutil reset All`);
     - moves the app, Application Support, caches and preference files to the Trash. `~/Library/Logs/Thaw` is kept if Thaw itself is installed.
     - Only the plan is tested (`MenubarExtrasTests`); it has never been run.
   - **Test runs:** the fork no longer starts inside the test host (`TestHosting`). It used to launch widget helpers into the real menu bar during tests.
   - **Thaw's full suite on this Mac (2026-11-17):** 3,561 passed. `SwapBarManagerTests/displayChangeRepositions` fails on unmodified Thaw beta 6 here too; it measures the live screen.

6. **Settings review and the left side: built (2026-11-17).** See `SETTINGS_REVIEW.md` for every item and where it went.
   - **Widgets page** (replaces Extras): Workspaces and Mic & Camera, each added or removed and placed Left (after the app menus) or Right (with the menu bar items).
   - **Named helpers:** `…extra.workspaces` ("Workspaces") and `…extra.lights` ("Mic & Camera") replace the numbered widget slots, and the demo is gone. Thaw's layout now names them properly.
   - **Left side** (`Thaw/MenubarFork/LeftBar/`): a panel per display, one level above the menu bar, just after the frontmost app's menus and short of the notch (or the middle without one). It shows that display's own desktops, folds to numbers when tight, hides when there's no room, under full-screen apps, or with an auto-hidden menu bar, and matches the bar's light or dark icons when Screen Recording allows reading them.
   - **Moved:** Make room to Visibility; Menubar's diagnostics under Troubleshooting › Diagnostics; Uninstall to About › ⋯; the welcome replay to About's existing item.
   - **Fixed in Thaw's pages for the fork:**
     - About says Menubar, based on Thaw;
     - the dead update controls are hidden;
     - Report a Bug copies diagnostics;
     - no changelog download, so Privacy's "no network calls" is true.

7. **Releases and updates: built (2026-11-18).** Code: `Thaw/MenubarFork/Updates/`, `Extras/release.sh`, `Extras/install.sh`. How to use them: `Extras/README.md`.
   - **Repository:** private [MarcusLai07/menubar](https://github.com/MarcusLai07/menubar), remote `origin`, pushed over SSH as `github-personal`. It's private because release zips contain PlatformRuntimeKit, which may not be distributed in a modified build without Thaw's permission.
   - **Versions:** Menubar has its own, starting at 0.1.0 (`Extras/Version.xcconfig`, `MenubarVersion` in Info.plist). Thaw's `MARKETING_VERSION` is left alone because Thaw's upgrade steps read it. Tags are `v0.1.0`; Thaw's tags have no `v`.
   - **Releasing:** `Extras/release.sh <version>` sets the version, builds, zips, tags, pushes and creates the GitHub release. Builds stay on this Mac, so no signing certificate goes to CI.
   - **Updater:**
     - checks `releases/latest` daily and from About or Check for Updates…, with the GitHub CLI's token;
     - downloads the zip and checks GitHub's checksum;
     - requires the new app to meet the running copy's designated requirement: same bundle ID, same Apple Development certificate;
     - moves the running copy to the Trash, puts the new one in its place, and restarts with Thaw's own restart.
   - **Settings:** About's update card and the Privacy page's network section. Settings runs in a process of its own, so it reads the updater's state from a file and sends commands as distributed notifications.
   - **Released:** 0.1.0, then 0.1.1. 0.1.0's updater looked for `gh` only in Homebrew's folders and missed Marcus's `~/.local/bin/gh`.
   - **Tested (2026-11-18):** a copy marked 0.0.9 found 0.1.1, downloaded it, checked it, swapped itself and restarted as 0.1.1 in about 4 seconds; its helpers came back. `/Applications/Menubar.app` is 0.1.1. 10 new tests (`MenubarUpdatesTests`) pass; so do Thaw's network inventory and navigation tests, and strict lint.

8. **Merged Thaw beta 7 (2026-11-18), released as 0.2.0.** The fork now sits on Thaw's `development` branch as of 8b34c731: beta 7 (3.0.0-beta.7, build 126) plus later fixes, 97 commits in all.
   - **Why:** hidden items' pictures in the second bar were sliced. Beta 6 kept pictures taken while an icon was still sliding in. Beta 7 and two later fixes (#1633, #1620) stop that.
   - **What changed for the fork:**
     - Thaw's About is now ThawUI's shared `AboutSettingsPane`, whose only updates card is Thaw's update channel. The fork shows its own `MenubarAboutPane` instead (`Thaw/MenubarFork/Settings/`), the beta 6 page with Menubar's card, through a `#if MENUBAR` in `ThawAboutPane`.
     - ThawUI is a remote package (1.5.1) now, not a folder.
     - PlatformRuntimeKit 1.2.17. Its licence terms are unchanged.
     - Thaw renamed its own "Custom Status Icon" page to Widgets, so the fork's page is "Menubar Widgets" in the sidebar.
     - Spacer labels moved out of Thaw's spacer manager into `Thaw/MenubarFork/Spacers/`, leaving four small hooks there.
     - Themes map onto Thaw's new glass finishes: Clear and Liquid were dropped, and theme files may also name edge, sheer, dim and invert.
     - The new "Space" helper is named "Menubar Space".
     - Lint pins raised by one line each for AppDelegate's body and SettingsView's length.
   - **Saved pictures:** pictures saved by beta 6 are used until retaken. Option-click Capture Hidden Items (Settings › Layout) retakes them all.
   - **Checked:** Thaw's full suite has 7,201 passing. 11 Layout and search item-menu tests fail the same way on unmodified upstream on this Mac, where a `ClosureMenuItem` cast fails. Strict lint passes. The installed build ran with its helpers, Workspaces against the notch, and about 0.6% CPU.

9. **Recording-indicator guard (2026-11-18), released as 0.2.1.** For Thaw issue #1454, which beta 7 doesn't fully fix.
   - **The cause:** Thaw captures the bar with ScreenCaptureKit, which lights macOS's purple recording indicator. When the indicator appears after Thaw has read where the items are, it pushes them aside. One item's crop then holds the purple pill, and its neighbours get slices.
   - **The guard:** `Thaw/MenubarFork/Capture/CaptureIndicatorGuard.swift` recognises a cut-off piece of the pill (about RGB 116, 124, 244, at a crop edge). One such crop in a capture source makes every crop from that source keep its prior picture.
   - **Saved pictures:** one that shows the pill gives way to any new picture. Without that, Thaw's "keep the taller picture" rule would keep the pill for good.
   - **Hooks in Thaw's code:** the per-source loop in `AXBoundsCropper.cropSource`, and one condition each in `preferredCachedImage` and `preferredRevealedImage`. Drop them once Thaw fixes #1454 itself.
   - **The mirror case (2026-11-19):** the bar was read while the indicator showed but photographed without it. No crop held the pill, and every hidden item's picture but Wi-Fi's sat about the indicator's width off: the end of one icon plus the start of the next.
     - The guard now also turns a source back when at least two of its crops, and at least half, run into both sides (`isShifted`).
     - A saved picture cut on both sides gives way to any new one (one more condition in `preferredCachedImage` and `preferredRevealedImage`), and `dropCut` drops such pictures whichever build took them.
     - Checked against the 15 saved pictures: the 4 cut hidden ones ran into both sides, and no good picture did (the battery and the clock touch one side). Capture Hidden Items already retakes one-sided cuts.
     - **Still happened on 0.4.1** (a 1x LED monitor, pictures taken 10:19): the same 4 straddles plus one-sided slices of CleanMyMac and Encore. They came from sources with too few cut crops for `isShifted`. Now a crop cut on both sides with an empty band of at least 3 pt between its two pieces (`isStraddle`) is turned back on its own, together with any crop from its source that runs into a side. A solid edge-to-edge icon has no band, so it still passes.
     - Why the pixels and positions disagreed: see "The cause, measured" below.
   - **0.2.2:** 4 s and 60 s after launch, `EarlierBuildPictures.dropCut` removes pictures an earlier build saved that run into an edge. Capture Hidden Items never retakes Control Center items such as Wi-Fi, so beta 6's slices of those stayed for good.
   - **The cause, measured (2026-11-19).** Found with Diagnostics on, a read-only recorder of the bar, and Retake All Pictures on LED MONITOR and on the built-in display. It wasn't the recording indicator: the indicator sits right of Wi-Fi, so it would have moved Wi-Fi's picture too, and Wi-Fi's was never cut.
     - **What every slice had in common:** each cut picture sat about 15 pt left of its icon, holding the end of the neighbour on its left and the start of its own icon. CleanMyMac's monitor started at column 17 instead of 3, and Claude's starburst at 28 instead of 13. Only third-party apps with a single item were cut; Wi-Fi never was.
     - **Two bars, not one:** macOS keeps one MenuBarAgent bar window per desktop. LED MONITOR has three desktops, so it has three bars (windows 24896, 24897 and 24898); the built-in display has one. Thaw photographed the bar with the highest window ID (24898), but read where items are drawn from the first bar Accessibility lists (24896), another desktop's.
     - **The bars fall out of step whenever the bar changes:** each redraws on its own schedule. When Spotlight was revealed at 11:39:09, the apps already reported every item 22 pt further left while one bar had moved half of them and another none. Over a minute of clock redraws, 24896 repainted about 0.27 s after 24898. Within one bar, where MenuBarAgent says an item is runs 0.3 to 0.45 s ahead of its pixels: Claude's seat moved at 11:48:28.541, and its icon finished drawing there at about 28.97.
     - **Where it got through:** when MenuBarAgent draws a third-party app's only item more than 2 pt from where the app says it is, `DrawnSeating` (Thaw's fix for items that report a seat beside their own) cuts the picture where MenuBarAgent draws it. After the screenshot it checked that spot against the same seats again, so it could never see that the pixels didn't match. Every other crop is checked against a fresh reading from the apps and turned back. That is why only third-party items sliced (Apple's, like Wi-Fi, are never moved), and why the slices came from the LED (1x): on the built-in display, positions and pixels come from the same, only bar.
   - **The fix:**
     - `MenuBarAgentWindow.windowIndex` picks the bar with the highest window ID on the display, the one `captureMenuBarHostingWindowAsync` photographs. The window ID comes from the private `_AXUIElementGetWindow` (`AXPrimitives.windowID(of:)`); without it, the first bar on the display as before.
     - `DrawnSeating.holdingStill` waits for the pixels where a moved crop will be cut to hold still, using the reveal's own pixel wait, which before only watched the frames the apps report. A crop whose pixels are still changing keeps its prior picture.
   - **Why the slices kept coming back:** saved pictures load only when Settings or the Thaw Bar first opens, but `dropCut` ran 4 s and 64 s after launch, on an empty cache, and the next save wrote the slices back. Hidden items are only retaken when their picture is missing, so the 10:19 slices were still on disk at 11:12. `mergeDiskCaptures` now drops pictures of two icons' ends as they load. Menubar also keeps Thaw's build number, 126, so "a picture from an earlier build" never applies across Menubar releases.
   - **The five failing tests (`GlyphCapturePolicyTests` and `RevealCaptureTallyTests`):** the tests were right. `5df4246c` let any saved picture whose ink touches both edges lose to anything new, even a blank. A solid icon, the tests' stand-in for a good picture, touches both edges too; what marks two icons' ends is the empty band between the pieces (`isStraddle`). `preferredCachedImage`, `preferredRevealedImage` and `dropCut` now test for that, and the five pass unchanged.
   - **Kept as a backstop:** the pill check, `isShifted` and `isStraddle` when cropping.
   - **Checked (2026-11-19):**
     - Retake All Pictures before the fix on LED MONITOR (1x) and the built-in display (2x), and twice with the fix installed on LED MONITOR: every hidden item's picture came out whole and centred, and the 10:19 slices were replaced. Settings › Menubar Bar › Display shows whole icons.
     - Not run with the fix on the built-in display: its bar couldn't be made the active one from a script. There it reads positions and pixels from its only bar, so the first change doesn't apply. W270 PRO wasn't connected.
     - A slice needs the bar to change during a capture, so a clean run shows nothing broke; it can't prove the slice is gone. The measurements above are the evidence for the cause.
     - Tests: 7,279 app tests pass, including the five and seven new ones; strict lint passes. Still failing: `SwapBarManagerTests/displayChangeRepositions` (known). `MenuBarWalkConcurrencyTests/readsAppsInParallel` failed once under load and passes alone. In ThawAX, `AXSubprocessClientTests` fails the same way on the unchanged code.

10. **Left side fixes (2026-11-18), released as 0.2.3.**
   - **The bug:** Workspaces sometimes vanished while an app was in front. The panel read where the app's menus end through Thaw's saved reading. Taken just as an app came forward, that reading can hold the previous app's menus, and it's kept until the next switch.
   - **The fix:** it now reads fresh (`getApplicationMenuFrame(bypassCache: true)`) and again 0.4 s after an app switch.
   - **Diagnostics:** Copy Diagnostics now lists why each display's panel last showed or hid.
   - **Not fixed, Thaw's:** a hidden item can keep its slot in the menu bar, an empty gap. Seen with Spotlight beside Notion Calendar, under Standard hiding. Thaw issue #1596 reports the same under Native hiding after switching desktops.

11. **Hang after waking from sleep (2026-11-18), fixed in 0.2.4.**
   - **The deadlock:** Thaw probes the menu bar with Accessibility hit tests off the main thread. One landed on the left-side panel and was served in-process while holding Accessibility's lock, and the panel's SwiftUI waited for the main thread. The main thread, in Thaw's menu bar read after wake, was waiting for that lock.
   - **The fix:** `MenubarLeftBarPanel` answers hit tests itself, `nonisolated`, without touching SwiftUI.
   - **Diagnosing hangs:** `sample <pid> 5` shows such stacks.

12. **Visualizer widget (2026-11-19).** Live bars for whatever the Mac is playing, ported from the DeskViz prototype. That prototype measured three desktop widgets with music playing: 16.6 MB and 4.2% CPU drawn with Core Animation, against 83 MB and 8.7% with Metal.
   - **The helper does it all:** `…extra.visualizer` ("Visualizer") listens through a Core Audio process tap on the system's output, runs one FFT per frame, and moves Core Animation layers in its own status item about 30 times a second (`VisualizerAudio.swift`, `VisualizerItem.swift` in `packages/ThawExtras`). Nothing crosses between the processes per frame. The snapshot channel only carries the settings (`visualizer` in the snapshot, plus the theme's `colors` for the accent).
   - **Why not Metal:** in DeskViz, Metal cost a fixed ~40 MB of GPU driver memory while drawing. Core Animation layers cost almost nothing in the process.
   - **App side:** `Thaw/MenubarFork/Visualizer/MenubarVisualizer.swift`. Settings › Menubar Widgets › Visualizer has a switch (`menubarVisualizerEnabled`, off by default), Style (spectrum or mirrored), Size (7 or 12 bars) and Colour (the menu bar's, or the theme's accent). The item's menu offers the same, plus System Audio Recording Settings… and Turn Off. Right side only, since the left panel is drawn by the app.
   - **Resting:** 10 fps after 3 s of silence, then no drawing at all until sound returns. It stops drawing while Thaw hides the item or the displays sleep, and stops listening 3 s later.
   - **Permission:** macOS asks once to let Visualizer record system audio. `assemble-extra-helper.sh` gives this helper only an `NSAudioCaptureUsageDescription` and the `com.apple.security.device.audio-input` entitlement. Until it's allowed, the tap hears silence and the menu says so.
   - **Tests:** `VisualizerBarsTests` (helper) and `MenubarVisualizerModelTests` (app).
   - **Desktop widgets (0.4.0):** the prototype's Bars (with peak caps and a reflection), Ring and Waveform, on the desktop. The Visualizer helper draws them too (`VisualizerDesk.swift`, `VisualizerDeskWidgets.swift`), from the same tap and analyser as the menu bar bars (`VisualizerEngine`), which listens while any of them can be seen.
     - Each widget is a non-activating panel just above the wallpaper, below the icons and every app, on every Space. Dragging one doesn't bring the helper forward. It pauses while covered (`occlusionState`) and runs at 60 fps, resting with the bars.
     - Settings › Visualizer: "In the menu bar" (the old switch), and "On the desktop" with a box for each widget (`menubarVisualizerDesktop`), Desktop colours (Violet, Ocean, Mint, Sunset or the accent; `menubarVisualizerDesktopColours`) and Move desktop widgets (`menubarVisualizerMoving`). The item's menu has the same widget boxes and Move.
     - With only desktop widgets on, the helper still runs and its menu bar item hides (`hidden` in the snapshot).
     - Places are saved in the helper's own defaults (`com.marcuslai.Menubar.extra.visualizer`, `deskFrame.<widget>`) and kept while a display still shows them.
     - `VisualizerDeskTests` renders each widget offscreen with `CARenderer` and checks it draws. Set `VISUALIZER_SHOTS=<folder>` to keep the pictures.
   - **Not yet:** bars on the left side; resizing desktop widgets.
13. **Desktop widgets (2026-11-19).** Service Status, Connection and Timeline, picked from Widgetscape's list after looking at it and at Übersicht. Übersicht was ruled out: no code changes since December 2023, and open reports of it not loading widgets on macOS 26 and later. Built natively instead, with nothing copied from either.
   - **Where they run:** in the app itself (`Thaw/MenubarFork/Desk/`), not in helpers. Helpers exist because macOS 27 hides menu bar items per app; desktop windows have no such limit. Each widget is a non-activating panel one level above Finder's desktop icons (so it takes clicks) and under every app, on every Space. Work stops while a widget is covered (`occlusionState`).
   - **Service Status:** reads each picked service's public `api/v2/status.json` (Statuspage and incident.io answer the same way; Slack has its own API) every 5 minutes, through an ephemeral session with no cookies. 15 services, each checked by hand; GitHub, Cloudflare, Claude, OpenAI and Slack by default. Each row keeps a strip of its last 24 checks, and clicking it opens the page.
   - **Connection:** every 30 seconds, and 2 seconds after a network change: a ping to the router (a datagram ICMP socket, no root needed), a DNS question for apple.com to the first DNS server, and a fetch of `captive.apple.com/hotspot-detect.html` over a plain TCP connection (URLSession would need an ATS exception for http). Its handshake time is the internet time, and an answer without "Success" means a Wi-Fi sign-in page. Wi-Fi strength comes from CoreWLAN without the network's name, so no Location permission.
   - **Timeline:** a 300 pt strip the full height of its display's visible area, on the left or right edge. Hours: working (9 to 18), waking (7 to 22) or the whole day. Only the 64 pt ruler takes the pointer (an almost clear fill, since clear pixels pass clicks through); the rest lets clicks reach the desktop. Pointing at the ruler magnifies the marks and opens a card with Join (Zoom, Meet, Teams, Webex, FaceTime, Whereby, Jitsi, Chime and Slack huddles) and Open Calendar. A timer watches the pointer while a card shows, since leaving over clear pixels may send no exit event.
   - **Calendars:** EventKit, as in Planner's `CalendarService`, with declined events left out. The hardened runtime needs `com.apple.security.personal-information.calendars` (in `Extras/Menubar.entitlements`) and the app needs `NSCalendarsFullAccessUsageDescription` (in Thaw's `Info.plist`). macOS asks when the Timeline is first turned on.
   - **Settings:** its own page, Settings › Desktop Widgets (split from Menubar Widgets on Marcus's ask; both go through one line in Thaw's `SettingsView`, `MenubarForkSettingsPane`). It opens with a map of the connected displays, arranged as in System Settings, with their wallpapers and the menu bar and Dock shaded, and every widget that's on drawn where it is. Dragging a card or a Visualizer widget there moves it on the desktop; the Timeline dropped on a display goes to that display's nearer edge. Below: each widget's settings, the Visualizer's desktop widgets (moved here) and a Stage Manager note when its strip covers a left-edge Timeline.
   - **Places per display:** a card's place is its display's UUID and its top-left corner measured from that display's top-left (`menubarDeskPlaceServiceStatus`, `menubarDeskPlaceConnection`; 0.4.2's global corner in `menubarDeskPlace.<card>` is still read). While its display is unplugged a card shows on the main display at the same distance, pulled inside it, and goes back when the display returns. The Timeline's display is `menubarDeskTimelineDisplay`. The main app moves the windows when these change, and re-places them when displays change.
   - **Visualizer places from Settings:** the map writes `menubarVisualizerPlaces` (a serial and the moved widget's frame); the app sends it in the snapshot (`places` in `MenubarVisualizerOptions`), and the helper applies each serial once (`deskPlacesSerial`), so a widget dragged on the desktop afterwards isn't put back. The map reads the helper's saved frames from its own defaults. One "Move widgets on the desktop" switch, still `menubarVisualizerMoving`, moves the cards and the Visualizer's widgets together.
   - **Tests:** `ServiceStatusModelTests`, `ConnectionCheckModelTests`, `DayTimelineModelTests`, `DeskPlacementTests` (places, the map's layout, Timeline drops) and `VisualizerDeskTests.placesFromSettings` cover the decisions; the windows, sockets and EventKit need checking by hand.
   - **Not yet:** scrolling the Timeline ahead, sizes for the cards, per-display places for the Visualizer's widgets (they keep global frames).

## Before Phase 2: AeroSpace (you set it up)

- Install it with `brew install --cask nikitabobko/tap/aerospace` and grant it Accessibility.
- It tiles windows by default. To try workspaces without tiling, use a starter config whose `on-window-detected` rule makes every window float.
- AeroSpace runs its own workspaces instead of macOS desktops. Read its guide's notes on macOS settings (Mission Control / "Displays have separate Spaces") before turning anything off.

## Risks

- **Thaw 3 is beta.** The fork inherits its bugs until upstream fixes them. Merging is our call, but skipping merges means missing their macOS fixes.
- **Merge cost grows with every Thaw file we touch.** We keep our changes in `Extras/` and the two hooks.
- **AeroSpace changes daily window handling.** If it doesn't stick, desktops need a fallback on native macOS desktops, which means private calls and fragile.
- **Space next to the notch is tight** on a 13.6" screen: the desktop strip, widgets and real items all compete for it.

## Open questions

- App name and bundle ID.
- ~~GitHub account for the fork.~~ MarcusLai07, private repo `menubar` (2026-11-18).
- Claude Usage and Planner data, three ways:
  - join their App Groups (needs the 7-day refresh job);
  - have those apps also write a small snapshot file we read;
  - read their group containers directly (macOS asks "access data from other apps").
