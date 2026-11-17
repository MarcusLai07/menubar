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

    /// Called from AppDelegate after the app launches.
    static func start(appState: AppState) {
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
                MenubarWidgetAssignments.order(placing: identifier, after: anchor, in: controller.sectionItemOrder[.visible] ?? []),
                for: .visible
            )
        }
        widgets.start()
        makeRoom.start(appState: appState)
        desktops.start(widgets: widgets)
        MenubarWidgetDemo.startIfRequested(widgets: widgets)
    }
}

/// A hidden check that the widget helpers work end to end. Turn it on with
/// `defaults write com.marcuslai.Menubar MenubarWidgetDemo -bool true` and relaunch.
///
/// A left click counts up in the title; a right click swaps to a menu, whose
/// entries swap back or remove the demo.
@MainActor
enum MenubarWidgetDemo {
    private static let key = "MenubarWidgetDemo"
    private static var widget: Int?
    private static var clicks = 0
    private static var showsMenu = false

    static func startIfRequested(widgets: MenubarWidgets) {
        guard UserDefaults.standard.bool(forKey: key) else { return }
        // The section controller starts during launch; claim once it can place the widget.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            widget = widgets.claim("demo") { event in handle(event, widgets: widgets) }
            show(widgets)
        }
    }

    private static func handle(_ event: MenubarWidgetEvent, widgets: MenubarWidgets) {
        switch event {
        case let .click(_, isRightClick):
            if isRightClick {
                showsMenu = true
            } else {
                clicks += 1
            }
        case .menu(id: "clicks"):
            showsMenu = false
        case .menu(id: "remove"):
            UserDefaults.standard.set(false, forKey: key)
            if let widget {
                widgets.release(widget)
            }
            widget = nil
            return
        case .menu, .segment:
            return
        }
        show(widgets)
    }

    private static func show(_ widgets: MenubarWidgets) {
        guard let widget else { return }
        var snapshot = MenubarWidgetSnapshot(
            title: "Menubar \(clicks)",
            symbol: "checkmark.seal",
            toolTip: "Menubar widget demo"
        )
        if showsMenu {
            snapshot.menu = [
                .init(title: "Clicked \(clicks) times"),
                .init(id: "clicks", title: "Back to counting clicks"),
                .separator,
                .init(id: "remove", title: "Remove the demo"),
            ]
        }
        widgets.update(widget, snapshot: snapshot)
    }
}
