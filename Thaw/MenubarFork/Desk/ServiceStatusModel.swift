//
//  ServiceStatusModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// How a service is doing, from its public status page. Ordered from best
/// to worst, so the worst of several is their max.
nonisolated enum ServiceHealth: Int, Comparable, Equatable {
    /// Not checked yet, or the page couldn't be read.
    case unknown
    case operational
    case maintenance
    case degraded
    case outage

    static func < (lhs: ServiceHealth, rhs: ServiceHealth) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The word beside a service's name.
    var label: String {
        switch self {
        case .unknown: String(localized: "Unknown")
        case .operational: String(localized: "OK")
        case .maintenance: String(localized: "Maintenance")
        case .degraded: String(localized: "Degraded")
        case .outage: String(localized: "Outage")
        }
    }
}

/// A service whose status page the widget can read without an account.
nonisolated struct StatusService: Identifiable, Equatable {
    enum Feed: Equatable {
        /// An Atlassian Statuspage or incident.io page: <page>/api/v2/status.json.
        case statusPage
        /// Slack's own status API.
        case slack
    }

    /// Stored in settings, so it never changes once shipped.
    let id: String
    let name: String
    /// The page a person reads; clicking the service's row opens it.
    let pageAddress: String
    let feed: Feed

    var page: URL? {
        URL(string: pageAddress)
    }

    /// The address the widget reads.
    var feedURL: URL? {
        switch feed {
        case .statusPage: page?.appending(path: "api/v2/status.json")
        case .slack: URL(string: "https://slack-status.com/api/v2.0.0/current")
        }
    }
}

/// The status pages on offer, which ones show, and how their answers read.
nonisolated enum ServiceStatusModel {
    /// Every service the widget can show, in the order it lists them.
    /// Each page was checked to answer status.json without signing in.
    static let catalog: [StatusService] = [
        service("github", "GitHub", "https://www.githubstatus.com"),
        service("cloudflare", "Cloudflare", "https://www.cloudflarestatus.com"),
        service("claude", "Claude", "https://status.claude.com"),
        service("openai", "OpenAI", "https://status.openai.com"),
        StatusService(id: "slack", name: "Slack", pageAddress: "https://slack-status.com", feed: .slack),
        service("vercel", "Vercel", "https://www.vercel-status.com"),
        service("netlify", "Netlify", "https://www.netlifystatus.com"),
        service("supabase", "Supabase", "https://status.supabase.com"),
        service("digitalocean", "DigitalOcean", "https://status.digitalocean.com"),
        service("npm", "npm", "https://status.npmjs.org"),
        service("figma", "Figma", "https://status.figma.com"),
        service("notion", "Notion", "https://www.notion-status.com"),
        service("linear", "Linear", "https://linearstatus.com"),
        service("discord", "Discord", "https://discordstatus.com"),
        service("zoom", "Zoom", "https://www.zoomstatus.com"),
    ]

    /// What shows before the person picks.
    static let defaultIDs = ["github", "cloudflare", "claude", "openai", "slack"]

    private static func service(_ id: String, _ name: String, _ page: String) -> StatusService {
        StatusService(id: id, name: name, pageAddress: page, feed: .statusPage)
    }

    // MARK: Choosing

    /// The chosen services in catalog order, from the stored list. An unknown
    /// id is skipped; nothing stored means the defaults.
    static func services(from stored: String?) -> [StatusService] {
        let ids = ids(from: stored)
        return catalog.filter { ids.contains($0.id) }
    }

    static func ids(from stored: String?) -> Set<String> {
        guard let stored else { return Set(defaultIDs) }
        return Set(stored.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// The stored form of ids, in catalog order so it stays stable.
    static func string(from ids: Set<String>) -> String {
        catalog.map(\.id).filter { ids.contains($0) }.joined(separator: ",")
    }

    // MARK: Reading

    /// What a status page said: its health and its own short description.
    struct Reading: Equatable {
        var health: ServiceHealth
        var description: String?
    }

    /// Reads a status.json or summary.json answer. Statuspage and incident.io
    /// both put an indicator of none, minor, major, critical or maintenance in
    /// `status`. Returns nil for anything else.
    static func readStatusPage(_ data: Data) -> Reading? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = object["status"] as? [String: Any],
              let indicator = status["indicator"] as? String
        else {
            return nil
        }
        let health: ServiceHealth = switch indicator {
        case "none": .operational
        case "minor": .degraded
        case "major", "critical": .outage
        case "maintenance": .maintenance
        default: .unknown
        }
        return Reading(health: health, description: status["description"] as? String)
    }

    /// Reads Slack's answer: `status` is "ok" or "active", with the open
    /// incidents in `active_incidents`, each an "outage", "incident" or "notice".
    static func readSlack(_ data: Data) -> Reading? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = object["status"] as? String
        else {
            return nil
        }
        if status == "ok" {
            return Reading(health: .operational, description: nil)
        }
        let incidents = object["active_incidents"] as? [[String: Any]] ?? []
        let types = Set(incidents.compactMap { $0["type"] as? String })
        let title = incidents.first?["title"] as? String
        if types.contains("outage") {
            return Reading(health: .outage, description: title)
        }
        if incidents.isEmpty, status != "active" {
            return Reading(health: .unknown, description: nil)
        }
        return Reading(health: .degraded, description: title)
    }

    static func read(_ data: Data, feed: StatusService.Feed) -> Reading? {
        switch feed {
        case .statusPage: readStatusPage(data)
        case .slack: readSlack(data)
        }
    }

    // MARK: Summing up

    /// The most checks kept per service, drawn as its strip of marks.
    static let historyLength = 24

    /// history with health added at the end, keeping the newest historyLength.
    static func appending(_ health: ServiceHealth, to history: [ServiceHealth]) -> [ServiceHealth] {
        Array((history + [health]).suffix(historyLength))
    }

    /// The word in the widget's corner for everything shown together.
    static func summary(_ healths: [ServiceHealth]) -> String {
        guard let worst = healths.max(), !healths.isEmpty else { return "" }
        switch worst {
        case .outage: return String(localized: "Outage")
        case .degraded: return String(localized: "Degraded")
        case .maintenance: return String(localized: "Maintenance")
        case .operational: return String(localized: "All clear")
        case .unknown: return String(localized: "Unknown")
        }
    }
}
