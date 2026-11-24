//
//  ConnectionCardTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI
import Testing
@testable import Thaw

@MainActor
@Suite("Connection card")
struct ConnectionCardTests {
    /// A card wider than its window is cut off at both sides, rounded corners and border with it.
    @Test("At its smallest width, the card with its four steps fits its window", arguments: [
        ConnectionLink.wired,
        .wifi(rssi: -50),
    ])
    func fitsSmallestWidth(link: ConnectionLink) {
        let board = ConnectionBoard()
        board.reading = ConnectionReading(link: link, router: "192.168.1.1", routerMs: 3, dnsMs: 0.4, internet: .signInPage)
        let host = NSHostingController(rootView: ConnectionCheckView(board: board, look: DeskLook()) {})
        let smallest = DeskCardKind.connection.minSize.width
        let fitted = host.sizeThatFits(in: CGSize(width: smallest, height: ConnectionCheckWidget.defaultSize.height))
        #expect(fitted.width <= smallest)
    }
}
