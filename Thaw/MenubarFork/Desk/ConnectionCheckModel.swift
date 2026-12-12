//
//  ConnectionCheckModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// How the Mac reaches its network.
nonisolated enum ConnectionLink: Equatable {
    /// Wi-Fi, with the signal in dBm (around -30 next to the router, -90 at the edge).
    case wifi(rssi: Int)
    /// Ethernet or any other wired or tethered link.
    case wired
    case none
}

/// What the internet check found.
nonisolated enum InternetResult: Equatable {
    /// Reached, with the time to connect in milliseconds.
    case reached(ms: Double)
    /// Something answered for the test page instead: a Wi-Fi sign-in page.
    case signInPage
    case failed
}

/// One round of checks. A time of nil means no answer.
nonisolated struct ConnectionReading: Equatable {
    var link: ConnectionLink
    /// The router's address, when the network has one.
    var router: String?
    var routerMs: Double?
    var dnsMs: Double?
    var internet: InternetResult
}

/// How one step from the Mac to the internet is doing.
nonisolated enum ConnectionStepState: Equatable {
    case good
    case slow
    case failed
    /// Not checked, or nothing to check, such as a router that ignores pings.
    case unknown
}

/// The answer to "is it me or the internet?".
nonisolated enum ConnectionVerdict: Equatable {
    case online(ms: Int)
    case slow(ms: Int)
    case weakWiFi
    case signIn
    case noInternet
    case dnsDown
    case routerDown
    case offline

    var title: String {
        switch self {
        case .online: String(localized: "Online")
        case .slow: String(localized: "Slow")
        case .weakWiFi: String(localized: "Weak Wi-Fi")
        case .signIn: String(localized: "Sign in to Wi-Fi")
        case .noInternet: String(localized: "No internet")
        case .dnsDown: String(localized: "Names don't resolve")
        case .routerDown: String(localized: "Router not answering")
        case .offline: String(localized: "Offline")
        }
    }

    var detail: String {
        switch self {
        case let .online(ms): String(localized: "\(ms) ms to the internet")
        case let .slow(ms): String(localized: "\(ms) ms to the internet, slower than usual")
        case .weakWiFi: String(localized: "Move closer to the router, or the connection may drop")
        case .signIn: String(localized: "This network shows a sign-in page first")
        case .noInternet: String(localized: "Your router answers, the internet doesn't. It's likely your provider.")
        case .dnsDown: String(localized: "Your router answers, but its DNS server doesn't")
        case .routerDown: String(localized: "Your Mac can't reach the router")
        case .offline: String(localized: "Not connected to a network")
        }
    }

    /// Whether the verdict is good news, a warning or bad news.
    var state: ConnectionStepState {
        switch self {
        case .online: .good
        case .slow, .weakWiFi, .signIn: .slow
        case .noInternet, .dnsDown, .routerDown, .offline: .failed
        }
    }
}

/// Turns one round of checks into a verdict and a state for each step.
nonisolated enum ConnectionCheckModel {
    /// How often the widget checks while it can be seen.
    static let interval: Duration = .seconds(30)
    /// How often it checks once it has been online for a while. A network
    /// change or a click still checks at once.
    static let steadyInterval: Duration = .seconds(120)
    /// Good rounds in a row before checks slow to steadyInterval.
    static let roundsBeforeSteady = 4

    /// How long to wait for the next round, after goodRounds good rounds in a row.
    static func interval(afterGoodRounds goodRounds: Int) -> Duration {
        goodRounds >= roundsBeforeSteady ? steadyInterval : interval
    }

    /// Below this signal, Wi-Fi is weak enough to drop.
    static let weakRSSI = -75
    /// Above this many milliseconds to the internet, it counts as slow.
    static let slowInternetMs = 150.0

    static func verdict(for reading: ConnectionReading) -> ConnectionVerdict {
        if reading.link == .none {
            return .offline
        }
        switch reading.internet {
        case .signInPage:
            return .signIn
        case let .reached(ms):
            if ms > slowInternetMs {
                return .slow(ms: Int(ms.rounded()))
            }
            return isWeak(reading.link) ? .weakWiFi : .online(ms: Int(ms.rounded()))
        case .failed:
            if reading.router == nil {
                return .offline
            }
            if reading.routerMs != nil {
                return reading.dnsMs == nil ? .dnsDown : .noInternet
            }
            // Many routers ignore pings, so silence alone isn't proof; weak Wi-Fi is the likelier cause.
            return isWeak(reading.link) ? .weakWiFi : .routerDown
        }
    }

    static func isWeak(_ link: ConnectionLink) -> Bool {
        if case let .wifi(rssi) = link {
            return rssi < weakRSSI
        }
        return false
    }

    /// The word for a Wi-Fi signal.
    static func strength(rssi: Int) -> String {
        switch rssi {
        case (-55)...: String(localized: "Excellent")
        case (-67)...: String(localized: "Strong")
        case weakRSSI...: String(localized: "Fair")
        default: String(localized: "Weak")
        }
    }

    static func linkState(_ link: ConnectionLink) -> ConnectionStepState {
        switch link {
        case .none: .failed
        case .wired: .good
        case let .wifi(rssi): rssi < weakRSSI ? .slow : .good
        }
    }

    /// A time's state: good up to good, slow up to slow, failed past it or without an answer.
    static func timeState(_ ms: Double?, good: Double, slow: Double) -> ConnectionStepState {
        guard let ms else { return .failed }
        if ms <= good { return .good }
        return ms <= slow ? .slow : .failed
    }

    /// Each step's state, from the Mac's link to the internet.
    static func steps(for reading: ConnectionReading) -> (link: ConnectionStepState, router: ConnectionStepState, dns: ConnectionStepState, internet: ConnectionStepState) {
        let internet: ConnectionStepState = switch reading.internet {
        case let .reached(ms): timeState(ms, good: slowInternetMs, slow: 400)
        case .signInPage: .slow
        case .failed: .failed
        }
        var router: ConnectionStepState = reading.router == nil ? .failed : timeState(reading.routerMs, good: 20, slow: 100)
        if reading.routerMs == nil, reading.router != nil, internet != .failed {
            // It ignores pings but passes traffic.
            router = .unknown
        }
        return (linkState(reading.link), router, timeState(reading.dnsMs, good: 80, slow: 300), internet)
    }

    /// A time for a step's label, or a dash without one.
    static func milliseconds(_ ms: Double?) -> String {
        guard let ms else { return "-" }
        return ms < 1 ? "<1 ms" : "\(Int(ms.rounded())) ms"
    }
}

// MARK: - Packets

/// The small packets the checks send, built and read without the network.
nonisolated enum ConnectionPackets {
    /// An ICMP echo request: type 8, code 0, checksum, identifier, sequence, payload.
    static func echoRequest(identifier: UInt16, sequence: UInt16) -> [UInt8] {
        var packet: [UInt8] = [8, 0, 0, 0, UInt8(identifier >> 8), UInt8(identifier & 0xFF), UInt8(sequence >> 8), UInt8(sequence & 0xFF)]
        packet += Array("menubar-ping".utf8)
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xFF)
        return packet
    }

    /// The internet checksum: the ones' complement of the ones' complement sum of 16-bit words.
    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var index = 0
        while index + 1 < bytes.count {
            sum += UInt32(bytes[index]) << 8 | UInt32(bytes[index + 1])
            index += 2
        }
        if index < bytes.count {
            sum += UInt32(bytes[index]) << 8
        }
        while sum >> 16 != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        return ~UInt16(sum)
    }

    /// Whether reply is the echo reply to sequence. macOS hands a datagram
    /// ICMP socket the reply with its IPv4 header in front, so that's skipped.
    static func isEchoReply(_ reply: [UInt8], sequence: UInt16) -> Bool {
        guard let first = reply.first else { return false }
        let headerLength = first >> 4 == 4 ? Int(first & 0x0F) * 4 : 0
        guard reply.count >= headerLength + 8 else { return false }
        let icmp = reply[headerLength...]
        let start = icmp.startIndex
        let replySequence = UInt16(icmp[start + 6]) << 8 | UInt16(icmp[start + 7])
        return icmp[start] == 0 && replySequence == sequence
    }

    /// A DNS query for name's A record, with recursion desired.
    static func dnsQuery(name: String, id: UInt16) -> [UInt8] {
        var packet: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in name.split(separator: ".") {
            let bytes = Array(label.utf8.prefix(63))
            packet.append(UInt8(bytes.count))
            packet += bytes
        }
        packet += [0, 0, 1, 0, 1]
        return packet
    }

    /// Whether reply answers the query with id. Any answer counts, an error
    /// included: the server responded, which is what's being timed.
    static func isDNSResponse(_ reply: [UInt8], id: UInt16) -> Bool {
        guard reply.count >= 12 else { return false }
        let replyID = UInt16(reply[0]) << 8 | UInt16(reply[1])
        return replyID == id && reply[2] & 0x80 != 0
    }
}
