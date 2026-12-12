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

    /// The size it was resized to, or the default.
    static var size: CGSize {
        DeskDisplays.cardSize(.encore, fallback: defaultSize)
    }

    /// The player draws its own colours; from its look it takes only the opacity.
    private let look: DeskLook
    private let menu: () -> [NSMenuItem]
    private let card = DeskCardHost(.encore)
    private var panel: DeskPanel? { card.panel }
    private var model: EncoreModel?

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
            let host = DeskHostingView(rootView: DeskLookOpacity(look: look) { WidgetRoot().environment(model) })
            let made = card.makePanel(host, size: Self.size, resizable: true, shared: menu)
            made.setFloating(model.floats)
            // Covered by windows, its progress and lyrics rest while the music plays on.
            made.onVisibilityChange = { [weak model] visible in model?.isOnScreen = visible }
            model.isOnScreen = made.isVisible
        } else {
            // A size reset in Settings puts it back at its place at the new size.
            place(force: panel?.frame.size != Self.size)
        }
        panel?.setShown(true)
        panel?.setMoving(isMoving)
    }

    /// Takes the player off the desktop and pauses the music, but keeps the
    /// sign-in and the song, so it comes back as it was. Close stops it.
    /// Only the first call pauses: it's made again for every settings change.
    func hide() {
        guard let panel, panel.isShown else { return }
        model?.page.pause()
        panel.setShown(false)
    }

    /// Puts the window back at its saved place when that was changed somewhere
    /// else, such as Settings' map, or always with force, as after the displays
    /// change.
    func place(force: Bool) {
        card.place(size: Self.size, force: force)
    }

    /// Stops the player for good: its hidden page, its audio and its window.
    func close() {
        model?.stop()
        model = nil
        card.close()
    }

    private func makeModel() -> EncoreModel {
        let model = EncoreModel()
        model.start()
        model.isPanelKey = { [weak self] in self?.panel?.isKey ?? false }
        model.onFloatsChanged = { [weak self] floats in self?.panel?.setFloating(floats) }
        model.dragWindow = { [weak self] ended in self?.panel?.dragByHandle(ended: ended) }
        return model
    }
}
