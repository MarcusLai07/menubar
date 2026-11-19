//
//  DrawnSeating.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import MenuBarModel

/// Puts one crop's items at the seats MenuBarAgent draws them in, when the crop asks for it.
/// AXBoundsCropper.Request.seatsOnDrawnBar says why.
nonisolated struct DrawnSeating: Sendable {
    let isOn: Bool
    let displayID: CGDirectDisplayID
    /// The reported frame of each item cut at its drawn seat.
    private(set) var reportedBounds: [String: CGRect] = [:]

    /// The candidates at their drawn seats, for those drawn away from the frame they report. One that no
    /// crop is safe for (DrawnSeats.occupied) is left out and rejected into pass, keeping its picture.
    /// Those moved onto a seat whose pixels were still changing when settlingPixels gave up are left out too; see
    /// holdingStill(_:settle:rejectingInto:).
    mutating func seat(
        _ candidates: [(item: MenuBarItem, bounds: CGRect)],
        using reader: any MenuBarCaptureReading,
        settlingPixels: @escaping PixelWait = waitForPixels,
        rejectingInto pass: inout MenuBarItemImageCache.CapturePass
    ) async -> [(item: MenuBarItem, bounds: CGRect)] {
        guard isOn else { return candidates }
        let seats = await reader.drawnSeats(for: candidates, displayID: displayID)
        var seated = [(item: MenuBarItem, bounds: CGRect)]()
        for (item, bounds) in candidates {
            if seats.occupied.contains(item.uniqueIdentifier) {
                MenuBarItemImageCache.diagLog.debug(
                    "axBoundsCapture: \(item.logString) at \(bounds) can't be cut clear of another app's drawn item; keeping its prior image"
                )
                pass.reject(item, .keepPrior)
            } else if let seat = seats.moved[item.uniqueIdentifier] {
                reportedBounds[item.uniqueIdentifier] = bounds
                MenuBarItemImageCache.diagLog.debug(
                    "axBoundsCapture: \(item.logString) reports \(bounds) but is drawn to one side; cropping at \(seat)"
                )
                seated.append((item, seat))
            } else {
                seated.append((item, bounds))
            }
        }
        let displayID = displayID
        return await holdingStill(seated, settle: { await settlingPixels($0, displayID, reader) }, rejectingInto: &pass)
    }

    /// Waits for the pixels at frames of a display's hosting window to hold still.
    typealias PixelWait = @Sendable ([CGRect], CGDirectDisplayID, any MenuBarCaptureReading) async -> RevealCaptureSession.PixelSettle

    /// The PixelWait a live crop uses: the reveal's own wait, on the hosting window it photographs.
    static let waitForPixels: PixelWait = { frames, displayID, reader in
        await RevealCaptureSession.waitForSettledPixels {
            await reader.hostingCapture(displayID: displayID).map { RevealCaptureSession.pixelFingerprint(of: frames, in: $0) }
        }
    }

    /// The candidates, less those moved onto a drawn seat whose pixels were still changing when settle gave up; those
    /// are rejected into pass and keep their pictures.
    ///
    /// MenuBarAgent reports a seat as soon as the bar changes, but draws the item there over the next 0.3 to 0.45 s
    /// (measured 2026-11-19, macOS 27.2). A crop cut at the seat sooner holds the end of one icon and the start of the
    /// next, and the check after the screenshot can't tell, because it reads the same seats. The pixel wait before the
    /// crop watched the frames the apps report, not these seats, so this one watches the seats.
    func holdingStill(
        _ candidates: [(item: MenuBarItem, bounds: CGRect)],
        settle: ([CGRect]) async -> RevealCaptureSession.PixelSettle,
        rejectingInto pass: inout MenuBarItemImageCache.CapturePass
    ) async -> [(item: MenuBarItem, bounds: CGRect)] {
        let moved = candidates.filter { reportedBounds[$0.item.uniqueIdentifier] != nil }
        guard isOn, !moved.isEmpty else { return candidates }
        let settled = await settle(moved.map(\.bounds))
        let changing = Set(moved.indices.filter { settled.mayBeChanging(at: $0) }.map { moved[$0].item.uniqueIdentifier })
        guard !changing.isEmpty else { return candidates }
        return candidates.filter { item, bounds in
            guard changing.contains(item.uniqueIdentifier) else { return true }
            MenuBarItemImageCache.diagLog.debug(
                "axBoundsCapture: \(item.logString) is still being drawn at its seat \(bounds); keeping its prior image"
            )
            pass.reject(item, .keepPrior)
            return false
        }
    }

    /// The candidates at the frames they report, which is what their apps are asked about.
    func reported(_ candidates: [(item: MenuBarItem, bounds: CGRect)]) -> [(item: MenuBarItem, bounds: CGRect)] {
        candidates.map { (item: $0.item, bounds: reportedBounds[$0.item.uniqueIdentifier] ?? $0.bounds) }
    }

    /// Frames read after a source's pixels, moved onto the seats MenuBarAgent draws now.
    struct Seated {
        /// Each item's frame, at its drawn seat when it is drawn away from it. A seat that changed
        /// meanwhile reads as movement.
        var bounds: [String: CGRect]
        /// Items another app's item is now drawn over, left out of bounds. Their crops are rejected
        /// even where a missing frame is forgiven.
        var occupied: Set<String> = []
    }

    /// See Seated.
    func seated(
        _ bounds: [String: CGRect],
        of items: [MenuBarItem],
        using reader: any MenuBarCaptureReading
    ) async -> Seated {
        guard isOn else { return Seated(bounds: bounds) }
        let live = items.compactMap { item in bounds[item.uniqueIdentifier].map { (item: item, bounds: $0) } }
        let seats = await reader.drawnSeats(for: live, displayID: displayID)
        for identifier in seats.occupied.sorted() {
            MenuBarItemImageCache.diagLog.debug("axBoundsCapture: another app's item is now drawn where \(identifier) was cut; keeping its prior image")
        }
        let seated = bounds.merging(seats.moved) { _, seat in seat }.filter { !seats.occupied.contains($0.key) }
        return Seated(bounds: seated, occupied: seats.occupied)
    }
}
