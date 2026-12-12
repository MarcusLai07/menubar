//
//  MenubarFork.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel

/// The Menubar fork's own additions to Thaw, started once the app is up.
///
/// Everything under Thaw/MenubarFork/ belongs to the fork and hooks into Thaw's
/// code in as few places as possible, so merging Thaw's updates stays easy.
@MainActor
enum MenubarFork {
    static let widgets = MenubarWidgets()
    static let makeRoom = MakeRoom()
    static let desktops = DesktopsStrip()
    static let lights = PrivacyLights()
    static let visualizer = MenubarVisualizer()
    static let desk = MenubarDesk()
    static let liveWallpaper = MenubarLiveWallpaper()
    static let leftBar = MenubarLeftBar()
    static let updates = MenubarUpdates()

    /// Called from AppDelegate after the app launches.
    static func start(appState: AppState) {
        // Tests run inside the app; widgets started there would appear in the
        // real menu bar and move what the tests measure.
        guard !TestHosting.isActive(environment: ProcessInfo.processInfo.environment) else { return }
        widgets.placeNewWidget = { [weak appState] identifier in
            guard let appState else { return }
            // Known before it appears, so it isn't filed as a new arrival.
            if appState.itemManager.knownItemIdentifiers.insert(identifier).inserted {
                appState.itemManager.persistKnownItemIdentifiers()
            }
            // Given a section and a place in its order before it starts, as
            // Thaw does for its stand-ins: an item macOS has no position for
            // is born concealed, where Thaw never sees it to move it.
            let controller = appState.menuBarManager.sectionController
            controller.setSection(.visible, identifier: identifier)
            let anchor = MenuBarItemTag.canonicalPersistentIdentifier(
                "\(ThawMenuBarIdentity.bundleIdentifier):\(ControlItemIdentifier.visible.rawValue)"
            )
            controller.setSectionOrder(
                MenubarWidgetPlacement.order(placing: identifier, after: anchor, in: controller.sectionItemOrder[.visible] ?? []),
                for: .visible
            )
        }
        widgets.start()
        makeRoom.start(appState: appState)
        desktops.fitsMenuBar = { [weak appState] fullWidth in
            guard let appState else { return true }
            return stripFits(fullWidth, appState: appState)
        }
        desktops.leftBar = leftBar
        lights.leftBar = leftBar
        desktops.start(widgets: widgets, spaceChanges: appState.spaceChanges)
        lights.start(widgets: widgets)
        visualizer.start(widgets: widgets)
        desk.start(appState: appState)
        liveWallpaper.start()
        updates.start(appState: appState)
        // After Thaw's own onboarding and the widgets have started.
        Task { @MainActor [weak appState] in
            try? await Task.sleep(for: .seconds(4))
            if let appState {
                // The layout's controller is only running once launch has settled.
                MenubarWidgets.removeNumberedWidgetLeftovers(controller: appState.menuBarManager.sectionController)
                MenubarSetup.showIfNeeded(appState: appState)
                EarlierBuildPictures.dropCut(from: appState.imageCache)
            }
            // Again once the saved pictures have surely loaded.
            try? await Task.sleep(for: .seconds(60))
            if let appState {
                EarlierBuildPictures.dropCut(from: appState.imageCache)
            }
        }
    }
}

extension MenubarFork {
    /// Whether the desktops strip at fullWidth fits the active menu bar
    /// beside every other shown item.
    static func stripFits(_ fullWidth: CGFloat, appState: AppState) -> Bool {
        guard let screen = NSScreen.screenWithActiveMenuBar ?? NSScreen.main else { return true }
        let itemManager = appState.itemManager
        let capacity = MenuBarCapacitySnapshot.capture(
            on: screen,
            items: itemManager.managedItems,
            overflowControlBounds: appState.menuBarManager.sectionController.nativeOverflowControlBounds(on: screen.displayID)
        )
        guard let available = capacity.availableWidth(applicationMenus: .visible) else { return true }
        let stripBundle = MenubarWidgetChannel.bundleIdentifier(.workspaces)
        let others = itemManager.itemCache[.visible]
            .filter { "\($0.tag.namespace)" != stripBundle && $0.tag != .controlCenter }
            .reduce(0) { $0 + $1.bounds.width }
        return DesktopsStripModel.fitsFull(fullWidth: fullWidth, availableWidth: available, otherItemsWidth: others)
    }
}
