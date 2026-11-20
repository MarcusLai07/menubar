//
//  EncoreWidget.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit

/// Encore: a YouTube Music player on the desktop. Unlike the small status
/// cards it's a resizable, interactive window with its own navigation, and it
/// keeps a hidden music.youtube.com page alive to play the audio. It sits at
/// the desktop level behind your windows (so the music plays on while it's
/// covered), or floats above them when you turn that on.
@MainActor
final class EncoreWidget {
    static let defaultSize = CGSize(width: 460, height: 640)
    static let minSize = CGSize(width: 380, height: 520)
    static let maxSize = CGSize(width: 900, height: 1200)
    static let sizeKey = "menubarDeskEncoreSize"

    /// Kept for parity with the other desktop widgets; Encore draws its own look.
    private let look: DeskLook
    private let menu: () -> [NSMenuItem]
    private var panel: DeskPanel?
    private var model: EncoreModel?
    /// The saved place the window was last put at, or saved from a drag.
    private var placedFrom: String?

    /// menu gives the entries every desktop widget shares.
    init(look: DeskLook, menu: @escaping () -> [NSMenuItem]) {
        self.look = look
        self.menu = menu
    }

    /// Shows the player, starting the hidden page the first time, or brings
    /// back a player that was hidden.
    func show(isMoving: Bool) {
        let model = model ?? makeModel()
        self.model = model
        if panel == nil {
            makePanel(model: model)
        }
        panel?.setShown(true)
        panel?.setMoving(isMoving)
    }

    /// Takes the player off the desktop and pauses the music, but keeps the
    /// hidden page and its sign-in, so it comes back as it was. Close stops it.
    /// Only the first call pauses: it's made again for every settings change.
    func hide() {
        guard let panel, panel.isShown else { return }
        model?.page.pause()
        panel.setShown(false)
    }

    func setMoving(_ moving: Bool) {
        panel?.setMoving(moving)
    }

    /// Puts the window back at its saved place when that was changed somewhere
    /// else, such as Settings' map, or always with force, as after the displays
    /// change.
    func place(force: Bool) {
        guard let panel else { return }
        let stored = UserDefaults.standard.string(forKey: DeskCardKind.encore.placeKey)
        guard force || stored != placedFrom else { return }
        placedFrom = stored
        panel.setFrame(DeskDisplays.cardFrame(.encore, size: panel.frame.size))
    }

    /// Stops the player for good: its hidden page, its audio and its window.
    func close() {
        model?.stop()
        model = nil
        panel?.close()
        panel = nil
    }

    private func makeModel() -> EncoreModel {
        let model = EncoreModel()
        model.start()
        model.isPanelKey = { [weak self] in self?.panel?.isKey ?? false }
        model.onFloatsChanged = { [weak self] floats in self?.panel?.setFloating(floats) }
        return model
    }

    private func makePanel(model: EncoreModel) {
        placedFrom = UserDefaults.standard.string(forKey: DeskCardKind.encore.placeKey)
        let size = Self.savedSize()
        let host = DeskHostingView(rootView: WidgetRoot().environment(model))
        host.contextMenu = { [weak self] in self?.contextMenu() }
        let panel = DeskPanel(
            frame: DeskDisplays.cardFrame(.encore, size: size),
            isMovable: true,
            content: host,
            resizable: true,
            minSize: Self.minSize,
            maxSize: Self.maxSize
        )
        panel.setFloating(model.floats)
        panel.onMoved = { [weak self] frame in
            self?.placedFrom = DeskDisplays.saveCard(.encore, frame: frame)
        }
        panel.onResized = { [weak self] frame in
            Self.saveSize(frame.size)
            self?.placedFrom = DeskDisplays.saveCard(.encore, frame: frame)
        }
        self.panel = panel
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        for item in self.menu() {
            menu.addItem(item)
        }
        return menu
    }

    private static func savedSize() -> CGSize {
        guard let parts = UserDefaults.standard.string(forKey: sizeKey)?.split(separator: "|"),
              parts.count == 2, let width = Double(parts[0]), let height = Double(parts[1])
        else {
            return defaultSize
        }
        return CGSize(
            width: min(max(width, minSize.width), maxSize.width),
            height: min(max(height, minSize.height), maxSize.height)
        )
    }

    private static func saveSize(_ size: CGSize) {
        UserDefaults.standard.set("\(Int(size.width.rounded()))|\(Int(size.height.rounded()))", forKey: sizeKey)
    }
}
