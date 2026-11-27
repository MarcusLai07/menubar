//
//  WidgetRoot.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI

/// Everything inside the widget panel.
struct WidgetRoot: View {
    @Environment(EncoreModel.self) private var app

    /// The widget zooms with its window. Within the clamp it's a true zoom
    /// (everything keeps its proportions); past the clamp it stops scaling and
    /// the layout gets more or less room instead — so cards reflow rather than
    /// turning illegibly small or cartoonishly large. It follows the window's
    /// shorter side for its shape, so a short, wide window doesn't zoom in
    /// and leave no room for the player.
    private static let referenceSize = CGSize(width: 560, height: 640)
    private static let minScale: CGFloat = 0.8
    private static let maxScale: CGFloat = 1.4

    static func contentScale(for size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let fit = min(size.width / referenceSize.width, size.height / referenceSize.height)
        return min(max(fit, minScale), maxScale)
    }

    var body: some View {
        GeometryReader { geo in
            let scale = Self.contentScale(for: geo.size)
            panelContent
                .frame(width: geo.size.width / scale, height: geo.size.height / scale, alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
        }
        .background(EncoreTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: EncoreTheme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: EncoreTheme.corner, style: .continuous).strokeBorder(EncoreTheme.hairline))
        .environment(\.colorScheme, .dark)
        .tint(.white)
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            HeaderBar()
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    MiniPlayer()
                }
                if app.showsNowPlaying {
                    NowPlayingView()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(1)
                }
                if !app.search.suggestions.isEmpty {
                    SuggestionList()
                        .padding(.trailing, 14)
                        .padding(.top, 4)
                        .zIndex(2)
                }
                if let toast = app.toast {
                    ToastView(text: toast)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 80)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .zIndex(3)
                }
            }
            .animation(.easeOut(duration: 0.2), value: app.toast)
        }
        .overlay {
            if let picker = app.playlistPicker {
                PlaylistPickerView(picker: picker)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var content: some View {
        switch app.currentRoute {
        case let .browse(endpoint, _):
            BrowseScreen(endpoint: endpoint).id(endpoint)
        case .search:
            SearchResultsView()
        case nil:
            switch app.tab {
            case .home: HomeView()
            case .explore: ExploreView()
            case .library: LibraryView()
            }
        }
    }
}

/// The top bar: back, tabs, search, and the ••• button, which opens the menu
/// or, dragged, moves the widget.
struct HeaderBar: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            if app.currentRoute != nil || app.showsNowPlaying {
                IconButton(systemImage: "chevron.left", size: 14) { withAnimation(.snappy) { app.back() } }
                    .help("Back")
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(EncoreTheme.accent)
                    .frame(width: 26)
            }
            ForEach(EncoreTab.allCases) { tab in
                let selected = app.tab == tab && app.currentRoute == nil && !app.showsNowPlaying
                Button { app.goTo(tab) } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 14, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? Color.white : EncoreTheme.secondary)
                        .padding(.horizontal, 6)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            SearchField().frame(minWidth: 140, maxWidth: 260)
            EncoreMenuButton()
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(EncoreTheme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(EncoreTheme.hairline).frame(height: 1) }
    }
}

/// The ••• button at the end of the header. A click opens Encore's menu; a
/// drag moves the player, as a window's title bar would, without having to
/// edit the desktop widgets first.
struct EncoreMenuButton: View {
    @Environment(EncoreModel.self) private var app
    @State private var hovering = false
    @State private var dragging = false

    /// How far the pointer moves, in the widget's points, before a press
    /// counts as a drag rather than a click.
    static let dragDistance: CGFloat = 3

    static func isDrag(_ translation: CGSize) -> Bool {
        (translation.width * translation.width + translation.height * translation.height) >= dragDistance * dragDistance
    }

    var body: some View {
        Image(systemName: "ellipsis.circle")
            .font(.system(size: 15))
            .foregroundStyle(hovering || dragging ? Color.white : EncoreTheme.secondary)
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            // One gesture for both, so a drag never also opens the menu. Its
            // translation is only read until the window starts moving, which
            // carries the view along with the pointer.
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard dragging || Self.isDrag(value.translation) else { return }
                        dragging = true
                        app.dragWindow(false)
                    }
                    .onEnded { _ in
                        if dragging {
                            dragging = false
                            app.dragWindow(true)
                        } else {
                            showMenu()
                        }
                    }
            )
            .help("Click for options, drag to move")
    }

    private func showMenu() {
        let menu = makeMenu()
        // After the gesture ends: the menu runs until it's closed. The pointer
        // places it, since the widget's zoom moves the button from where
        // AppKit would find it.
        Task { @MainActor in
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    private func makeMenu() -> NSMenu {
        let app = app
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.appearance = NSAppearance(named: .darkAqua)
        if app.session.state == .signedIn {
            menu.addItem(DeskMenu.item("Sign Out") { Task { await app.signOut() } })
        } else {
            if app.session.state == .expired {
                let note = NSMenuItem(title: "Your sign-in has expired", action: nil, keyEquivalent: "")
                note.isEnabled = false
                menu.addItem(note)
            }
            for profile in app.browserProfiles {
                let item = DeskMenu.item("Sign in with \(app.browserName) — \(profile.name)") { app.importFromBrowser(profile) }
                item.isEnabled = !app.isImporting
                menu.addItem(item)
            }
            menu.addItem(DeskMenu.item("Sign in with Google…") { app.showSignIn() })
        }
        menu.addItem(.separator())
        let floats = DeskMenu.item("Float Above Windows") { app.floats.toggle() }
        floats.state = app.floats ? .on : .off
        menu.addItem(floats)
        menu.addItem(DeskMenu.item("Reload YouTube Music") { app.page.loadHome() })
        menu.addItem(MenubarFork.desk.closeEncoreItem())
        return menu
    }
}
