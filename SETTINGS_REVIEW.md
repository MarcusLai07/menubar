# Settings review

Written 2026-11-17, after Phases 0–5. It covers every Settings page, Thaw's and the fork's, and recommends what to keep, move, merge, hide or fix. Each item has an id, so you can answer with "yes to all" or "no to B2".

Nothing here has been changed yet.

## Summary

- **The fork's Extras page becomes a Widgets page** in the StableBar model: a list of widgets you add or remove, each placed Left or Right. Everything else on Extras moves to where Thaw already keeps that kind of thing.
- **Thaw's dead or upstream-pointing controls** get hidden or redirected in the fork: updates, Report a Bug, Support Thaw, and the What's New download.
- **The menu bar's left side becomes usable.** The desktops strip, renamed **Workspaces** after StableBar, can sit left of the notch, after the app menus.

## A. Where the fork's settings go

| Id | Now | Recommendation | Why |
|---|---|---|---|
| A1 | Settings › **Extras** (Desktops, Widgets, Hidden items, Setup, Diagnostics, Uninstall) | Rename it **Widgets**, a list of widgets in the StableBar model. Each has **Add/Remove**, a **Position** (Left or Right) and its own settings. Workspaces keeps its switching status and Set Up Shortcuts; Mic & Camera has none yet. | One page for "things Menubar adds to the bar", with add, remove and place, as in StableBar. |
| A2 | Extras › Hidden items › **Make room** | Move to **Visibility**, in a new section **When hidden items don't fit**. | Visibility already covers how hidden items appear. Make room is part of that. |
| A3 | Extras › **Diagnostics** | Merge into **Troubleshooting › Diagnostics**: add **Widgets** (each helper's state), **Crash reports** (last 7 days, Show in Finder) and **Copy Diagnostics** under Thaw's Detailed logging. | One place for troubleshooting. Thaw's tab has logs but no crash list or copy-for-a-report. |
| A4 | Extras › **Uninstall Menubar…** | Move to **About**, as a footer button beside Source Code and Credits. | You asked for it there. About is where an app describes itself. |
| A5 | Extras › Setup › **Show Welcome Again** | Move to **About › … › Show Welcome Screens Again**. It shows Thaw's welcome, then Menubar's setup. | Two "show welcome" buttons in two places is one too many. |
| A6 | Appearance › **Themes** strip | Keep. After you change a colour by hand in the editor below, the strip shows **Custom** instead of the last theme. | Today the strip can claim "Nord" after you've changed it. |
| A7 | Workspaces' ⌃⌥⌘ desktop shortcuts | Show them read-only on the Workspaces widget, listing the keys in use. Don't add them to Thaw's **Shortcuts** page. | They're macOS's own shortcuts, not Thaw's. The Shortcuts page records Thaw's hotkeys only. |
| A8 | The hidden **demo widget** ("Menubar 0") | Remove the demo code and its saved slot. | It was scaffolding for Phase 1. The real widgets prove the path now. |

## B. Thaw's controls that are dead or misleading in the fork

| Id | Where | What's wrong | Recommendation |
|---|---|---|---|
| B1 | **About › Updates** card | Updates are off in the fork. The channel picker, Automatic updates and Check Now do nothing, and Check Now stays greyed out. | Hide the card under `MENUBAR`. Show the version and "Updates come from your own builds" instead. |
| B2 | **Simple Mode › Check for updates automatically** | Dead for the same reason. | Hide under `MENUBAR`. |
| B3 | **Privacy › Network access** says the build makes no network calls | Not true: **What's New** still downloads Thaw's changelog from GitHub, at upgrade and from About. | Turn off the release-notes download under `MENUBAR`, so the statement holds. What's New then shows Thaw's notes bundled with the source, if any, or nothing. |
| B4 | **About › Report a Bug** | Opens Thaw's GitHub issues, so fork bugs would land on Thaw's maintainers. | Change it to **Copy Diagnostics** (A3) in the fork. There's no fork tracker yet. |
| B5 | **About › Support Thaw** (sponsors) and **Help Translate** | Point at upstream. | Keep **Support Thaw**: credit where it's due. Hide **Help Translate** (Crowdin), since fork strings don't go there. |
| B6 | **About** header says "Thaw" (hard-coded) | The app is Menubar. | Show **Menubar**, with "Based on Thaw" under it, linked to the source. The GPL credit stays visible. |

## C. Overlaps to leave as they are

| Id | Overlap | Recommendation |
|---|---|---|
| C1 | **Experiments › Camera and microphone watch** vs the **Mic & Camera** widget | Keep both. Thaw's collapses the bar and announces while you record or present. Ours is just the lights. Each gets a one-line note pointing at the other. |
| C2 | "Space" in Thaw's pages vs "desktop" in the fork's | Leave Thaw's wording alone (fewer upstream edits). The fork says "desktop", as Mission Control does. |
| C3 | Several ways to make room: Hide app menus (General), Move items that don't fit (Layout), Make room (A2), the second bar | After A2 they sit on two pages. Moving Thaw's own controls would mean upstream edits for little gain. |
| C4 | Simple Mode switch in General and in the toolbar's More menu | Upstream's choice; leave it. |
| C5 | The **Scripts** page (an "In development" placeholder nothing links to) | Leave it; it's invisible. |

## D. The left side of the menu bar, and names

- **D1 Widgets can sit on the left.** macOS only puts status items on the right, so a left-side widget is a small panel of Menubar's own, at menu bar level, placed **just after the frontmost app's menus**. Thaw already measures where those end (`getApplicationMenuFrame`) and where the notch is.
  - The real menu bar stays visible, so StableBar's panel bug doesn't come back.
  - Clicks land exactly, without the macOS 27 centre-click workaround.
  - **Each display gets its own panel showing that display's desktops**, which status items can't do (Phase 2's "each display's own desktops").
  - When an app's menus run long and leave no room before the notch, the panel shrinks to numbers, then hides until there's room.
  - It hides with the menu bar: full-screen apps, and an auto-hidden bar.
- **D2 Proper names.** Today the helpers are generic "Menubar Widget 1–8", which is what Thaw's Layout and item names show. Each widget gets its own named helper:
  - **Workspaces** (`…extra.workspaces`), the StableBar name for the desktops strip;
  - **Mic & Camera** (`…extra.lights`).

  Their saved places in the bar reset once, because the bundle IDs change.
- **D3 Add or remove.** Each widget can be added or removed on the Widgets page (A1). Removing one quits its helper and takes it off the bar. Workspaces and Mic & Camera start added, as today.

## Status: built 2026-11-17

Everything above is built.

**Where it differs from the plan:**
- **A4:** Uninstall is in About's **⋯** menu, in the place of Help Translate (B5), not in the footer. Thaw's lint records About's exact body length, so the page could only take line-for-line swaps.
- **A5:** About's **Show Welcome Screens Again** replays Thaw's welcome, then shows Menubar's once Thaw's window closes.
- **B3:** the release-notes download is off in both places that fetched it: What's New, and the upgrade check.

**Also fixed while building:**
- Mic & Camera's helper wouldn't launch: the "&" in its name broke the XML in its Info.plist.
- Old "Menubar Widget N" bundles were cleared out of incremental builds.
- Stale layout rows from the numbered slots were removed once the layout is running.
- The left panel was refreshing every 2 s; it now redraws only on a real change (Menubar back to about 1% of a core).

**Checked here:**
- **Tests:** 46 fork tests, the 17 tests of Thaw's sidebar and navigation, and 14 helper tests pass.
- **Helpers:** both named helpers run.
- **Left side:** on the left, Workspaces sits right after the app menus and follows them as apps change. The monitor shows its own three desktops.
