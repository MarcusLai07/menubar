//
//  PrivacyLightsModelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Mic and camera lights")
struct PrivacyLightsModelTests {
    private typealias Model = PrivacyLightsModel

    @Test("Nothing in use hides the widget and draws nothing")
    func idle() {
        let state = Model.State(micInUse: false, cameraInUse: false)
        #expect(Model.snapshot(for: state).isHidden == true)
        #expect(Model.image(for: state) == nil)
    }

    @Test("A dot per device in use, mic first, and the menu says which")
    func inUse() throws {
        let both = Model.State(micInUse: true, cameraInUse: true)
        let snapshot = Model.snapshot(for: both)
        let image = try #require(Model.image(for: both))

        #expect(snapshot.isHidden == false)
        #expect(snapshot.toolTip == "Microphone in use, Camera in use")
        #expect(image.size.width == 2 * Model.dotSize + Model.dotGap)
        #expect(snapshot.menu?.compactMap(\.id) == ["microphone", "camera"])

        let camera = Model.snapshot(for: Model.State(micInUse: false, cameraInUse: true))
        #expect(camera.toolTip == "Camera in use")
        #expect(try #require(Model.image(for: Model.State(micInUse: false, cameraInUse: true))).size.width == Model.dotSize)
    }

    @Test("A widget's hidden flag is stored as the helper reads it")
    func hiddenKey() throws {
        let data = try JSONEncoder().encode(MenubarWidgetSnapshot(isHidden: true))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["hidden"] as? Bool == true)
    }
}
