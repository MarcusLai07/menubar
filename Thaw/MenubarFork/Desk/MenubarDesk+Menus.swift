//
//  MenubarDesk+Menus.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit

extension MenubarDesk {
    /// Adds the fork's entries to the menu of Menubar's own menu bar icon, in
    /// a group of their own above the one that ends with Quit: Open YouTube
    /// Music while the player isn't on the desktop, and Close YouTube Music
    /// while it runs, shown or hidden. A hidden player gets both.
    func addingControlMenuItems(to menu: NSMenu) -> NSMenu {
        var items: [NSMenuItem] = []
        if !showsEncore {
            items.append(DeskMenu.item(String(localized: "Open YouTube Music")) { [weak self] in self?.showsEncore = true })
        }
        if encore != nil {
            items.append(DeskMenu.item(String(localized: "Close YouTube Music")) { [weak self] in self?.closeEncore() })
        }
        guard !items.isEmpty else { return menu }
        let index = menu.items.lastIndex(where: \.isSeparatorItem) ?? menu.items.count
        for item in items.reversed() {
            menu.insertItem(item, at: index)
        }
        menu.insertItem(.separator(), at: index)
        return menu
    }

    // MARK: Menus

    enum Widget {
        case serviceStatus
        case connection
        case timeline
        case encore
    }

    /// The entries at the end of every desktop widget's right-click menu.
    func menuItems(_ widget: Widget) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        let edit = DeskMenu.item(String(localized: "Edit Widgets"), symbol: "rectangle.and.hand.point.up.left") { [weak self] in self?.isMoving.toggle() }
        edit.state = isMoving ? .on : .off
        items.append(edit)
        items.append(DeskMenu.item(String(localized: "Widget Settings…"), symbol: "gearshape") { [weak self] in
            guard let appState = self?.appState else { return }
            appState.navigationState.settingsNavigationIdentifier = .menubarDesktopWidgets
            appState.activate(withPolicy: appState.userWindowActivationPolicy)
            appState.openWindow(.settings)
        })
        items.append(DeskMenu.item(String(localized: "Remove from Desktop"), symbol: "xmark.circle") { [weak self] in
            switch widget {
            case .serviceStatus: self?.showsServiceStatus = false
            case .connection: self?.showsConnection = false
            case .timeline: self?.showsTimeline = false
            case .encore: self?.showsEncore = false
            }
        })
        return items
    }
}
