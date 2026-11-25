//
//  EncoreImageStoreTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Encore fetches artwork at the size it's drawn")
@MainActor
struct EncoreImageStoreTests {
    private let cover = URL(string: "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj")!

    @Test("A small row asks for a small copy, rounded up to a shared size")
    func smallRow() {
        let sized = ImageStore.sized(cover, pixels: 80)
        #expect(sized.side == 128)
        #expect(sized.url.absoluteString == "https://lh3.googleusercontent.com/abc=w128-h128-l90-rj")
    }

    @Test("A big cover asks for a big copy, up to the largest size")
    func bigCover() {
        #expect(ImageStore.sized(cover, pixels: 700).side == 720)
        #expect(ImageStore.sized(cover, pixels: 5000).side == 1080)
    }

    @Test("Artwork from other servers is fetched as it is")
    func otherServer() {
        let video = URL(string: "https://i.ytimg.com/vi/xyz/hqdefault.jpg")!
        let sized = ImageStore.sized(video, pixels: 80)
        #expect(sized.url == video)
        #expect(sized.side == 128, "Still decoded no larger than drawn")
    }
}
