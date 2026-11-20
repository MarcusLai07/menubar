//
//  MenubarDesk+Defaults.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

extension UserDefaults {
    // By key path, so changes made in the Settings process can be observed.
    // Each is named after its key in MenubarDesk.
    @objc dynamic var menubarDeskServiceStatus: Bool {
        bool(forKey: MenubarDesk.serviceStatusKey)
    }

    @objc dynamic var menubarDeskServices: String? {
        string(forKey: MenubarDesk.servicesKey)
    }

    @objc dynamic var menubarDeskConnection: Bool {
        bool(forKey: MenubarDesk.connectionKey)
    }

    @objc dynamic var menubarDeskEncore: Bool {
        bool(forKey: MenubarDesk.encoreKey)
    }

    @objc dynamic var menubarDeskPlaceEncore: String? {
        string(forKey: DeskCardKind.encore.placeKey)
    }

    @objc dynamic var menubarDeskTimeline: Bool {
        bool(forKey: MenubarDesk.timelineKey)
    }

    @objc dynamic var menubarDeskTimelineEdge: String? {
        string(forKey: MenubarDesk.timelineEdgeKey)
    }

    @objc dynamic var menubarDeskTimelineDisplay: String? {
        string(forKey: MenubarDesk.timelineDisplayKey)
    }

    @objc dynamic var menubarDeskPlaceServiceStatus: String? {
        string(forKey: DeskCardKind.serviceStatus.placeKey)
    }

    @objc dynamic var menubarDeskPlaceConnection: String? {
        string(forKey: DeskCardKind.connection.placeKey)
    }

    @objc dynamic var menubarDeskTimelineHours: String? {
        string(forKey: MenubarDesk.timelineHoursKey)
    }

    @objc dynamic var menubarDeskTimelineWidth: Double {
        double(forKey: MenubarDesk.timelineWidthKey)
    }

    @objc dynamic var menubarDeskLookServiceStatus: String? {
        string(forKey: DeskWidgetID.serviceStatus.lookKey)
    }

    @objc dynamic var menubarDeskLookConnection: String? {
        string(forKey: DeskWidgetID.connection.lookKey)
    }

    @objc dynamic var menubarDeskLookTimeline: String? {
        string(forKey: DeskWidgetID.timeline.lookKey)
    }

    @objc dynamic var menubarDeskLookEncore: String? {
        string(forKey: DeskWidgetID.encore.lookKey)
    }

    @objc dynamic var menubarDeskSizeServiceStatus: String? {
        string(forKey: DeskCardKind.serviceStatus.sizeKey)
    }

    @objc dynamic var menubarDeskSizeConnection: String? {
        string(forKey: DeskCardKind.connection.sizeKey)
    }

    @objc dynamic var menubarDeskEncoreSize: String? {
        string(forKey: DeskCardKind.encore.sizeKey)
    }

    @objc dynamic var menubarDeskTimelineTitles: Any? {
        object(forKey: MenubarDesk.timelineTitlesKey)
    }

    @objc dynamic var menubarDeskTimelineHiddenCalendars: [String]? {
        stringArray(forKey: MenubarDesk.timelineHiddenCalendarsKey)
    }
}
