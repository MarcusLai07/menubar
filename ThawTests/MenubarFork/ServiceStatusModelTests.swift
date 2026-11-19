//
//  ServiceStatusModelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Service Status")
struct ServiceStatusModelTests {
    private func page(_ indicator: String, _ description: String = "Words") -> Data {
        Data(#"{"page":{"name":"X"},"status":{"indicator":"\#(indicator)","description":"\#(description)"}}"#.utf8)
    }

    @Test("A status page's indicator becomes its health")
    func statusPageIndicators() {
        #expect(ServiceStatusModel.readStatusPage(page("none", "All Systems Operational")) == ServiceStatusModel.Reading(health: .operational, description: "All Systems Operational"))
        #expect(ServiceStatusModel.readStatusPage(page("minor"))?.health == .degraded)
        #expect(ServiceStatusModel.readStatusPage(page("major"))?.health == .outage)
        #expect(ServiceStatusModel.readStatusPage(page("critical"))?.health == .outage)
        #expect(ServiceStatusModel.readStatusPage(page("maintenance"))?.health == .maintenance)
        #expect(ServiceStatusModel.readStatusPage(page("sideways"))?.health == .unknown)
    }

    @Test("Anything that isn't a status answer reads as nothing")
    func malformedPages() {
        #expect(ServiceStatusModel.readStatusPage(Data("<html>".utf8)) == nil)
        #expect(ServiceStatusModel.readStatusPage(Data(#"{"status":"ok"}"#.utf8)) == nil)
        #expect(ServiceStatusModel.readSlack(Data("[]".utf8)) == nil)
    }

    @Test("Slack's answer: ok, an incident or an outage")
    func slack() {
        let ok = Data(#"{"status":"ok","active_incidents":[]}"#.utf8)
        let incident = Data(#"{"status":"active","active_incidents":[{"type":"incident","title":"Slow uploads"}]}"#.utf8)
        let outage = Data(#"{"status":"active","active_incidents":[{"type":"notice","title":"A"},{"type":"outage","title":"B"}]}"#.utf8)
        #expect(ServiceStatusModel.readSlack(ok) == ServiceStatusModel.Reading(health: .operational, description: nil))
        #expect(ServiceStatusModel.readSlack(incident) == ServiceStatusModel.Reading(health: .degraded, description: "Slow uploads"))
        #expect(ServiceStatusModel.readSlack(outage)?.health == .outage)
        #expect(ServiceStatusModel.read(ok, feed: .slack)?.health == .operational)
    }

    @Test("The chosen services come back in catalog order, unknown ids skipped")
    func choosing() {
        #expect(ServiceStatusModel.services(from: nil).map(\.id) == ServiceStatusModel.defaultIDs)
        #expect(ServiceStatusModel.services(from: "slack, github,nope").map(\.id) == ["github", "slack"])
        #expect(ServiceStatusModel.services(from: "").isEmpty, "Everything turned off stays off")
        #expect(ServiceStatusModel.string(from: ["zoom", "github", "claude"]) == "github,claude,zoom")
    }

    @Test("Every service has a page and a feed to read")
    func catalogAddresses() {
        for service in ServiceStatusModel.catalog {
            #expect(service.page != nil, "\(service.id)")
            #expect(service.feedURL?.scheme == "https", "\(service.id)")
        }
        #expect(ServiceStatusModel.catalog.first?.feedURL?.absoluteString == "https://www.githubstatus.com/api/v2/status.json")
        #expect(Set(ServiceStatusModel.catalog.map(\.id)).count == ServiceStatusModel.catalog.count)
    }

    @Test("History keeps the newest checks")
    func history() {
        var history: [ServiceHealth] = []
        for _ in 0 ..< ServiceStatusModel.historyLength {
            history = ServiceStatusModel.appending(.operational, to: history)
        }
        history = ServiceStatusModel.appending(.outage, to: history)
        #expect(history.count == ServiceStatusModel.historyLength)
        #expect(history.last == .outage)
    }

    @Test("The corner word is the worst state shown")
    func summary() {
        #expect(ServiceStatusModel.summary([.operational, .maintenance]) == "Maintenance")
        #expect(ServiceStatusModel.summary([.operational, .degraded, .maintenance]) == "Degraded")
        #expect(ServiceStatusModel.summary([.outage, .degraded]) == "Outage")
        #expect(ServiceStatusModel.summary([.operational, .unknown]) == "All clear", "One unread page doesn't outweigh the rest")
        #expect(ServiceStatusModel.summary([.unknown]) == "Unknown")
        #expect(ServiceStatusModel.summary([]).isEmpty)
    }
}
