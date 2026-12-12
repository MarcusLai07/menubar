//
//  ConnectionCheckModelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Connection")
struct ConnectionCheckModelTests {
    private func reading(
        link: ConnectionLink = .wifi(rssi: -50),
        router: String? = "192.168.1.1",
        routerMs: Double? = 3,
        dnsMs: Double? = 14,
        internet: InternetResult = .reached(ms: 18)
    ) -> ConnectionReading {
        ConnectionReading(link: link, router: router, routerMs: routerMs, dnsMs: dnsMs, internet: internet)
    }

    @Test("Reaching the internet quickly is Online, with the time")
    func online() {
        let verdict = ConnectionCheckModel.verdict(for: reading())
        #expect(verdict == .online(ms: 18))
        #expect(verdict.detail == "18 ms to the internet")
        #expect(verdict.state == .good)
    }

    @Test("Slow, weak Wi-Fi and sign-in pages are warnings")
    func warnings() {
        #expect(ConnectionCheckModel.verdict(for: reading(internet: .reached(ms: 420))) == .slow(ms: 420))
        #expect(ConnectionCheckModel.verdict(for: reading(link: .wifi(rssi: -82))) == .weakWiFi)
        #expect(ConnectionCheckModel.verdict(for: reading(internet: .signInPage)) == .signIn)
        #expect(ConnectionCheckModel.verdict(for: reading(link: .wired, internet: .signInPage)).state == .slow)
    }

    @Test("When the internet fails, the first step that fails is the answer")
    func failures() {
        #expect(ConnectionCheckModel.verdict(for: reading(link: .none, internet: .failed)) == .offline)
        #expect(ConnectionCheckModel.verdict(for: reading(router: nil, routerMs: nil, internet: .failed)) == .offline)
        #expect(ConnectionCheckModel.verdict(for: reading(internet: .failed)) == .noInternet, "The router and DNS answer: it's past them")
        #expect(ConnectionCheckModel.verdict(for: reading(dnsMs: nil, internet: .failed)) == .dnsDown)
        #expect(ConnectionCheckModel.verdict(for: reading(routerMs: nil, internet: .failed)) == .routerDown)
        #expect(ConnectionCheckModel.verdict(for: reading(link: .wifi(rssi: -85), routerMs: nil, internet: .failed)) == .weakWiFi)
    }

    @Test("A router that ignores pings but passes traffic isn't marked failed")
    func silentRouter() {
        let steps = ConnectionCheckModel.steps(for: reading(routerMs: nil))
        #expect(steps.router == .unknown)
        #expect(steps.internet == .good)
        #expect(ConnectionCheckModel.steps(for: reading(routerMs: nil, internet: .failed)).router == .failed)
    }

    @Test("Each step's time sets its colour")
    func stepTimes() {
        let steps = ConnectionCheckModel.steps(for: reading(routerMs: 60, dnsMs: 500, internet: .reached(ms: 90)))
        #expect(steps.link == .good)
        #expect(steps.router == .slow)
        #expect(steps.dns == .failed)
        #expect(steps.internet == .good)
        #expect(ConnectionCheckModel.steps(for: reading(link: .wifi(rssi: -80))).link == .slow)
    }

    @Test("Signal and time words")
    func words() {
        #expect(ConnectionCheckModel.strength(rssi: -40) == "Excellent")
        #expect(ConnectionCheckModel.strength(rssi: -60) == "Strong")
        #expect(ConnectionCheckModel.strength(rssi: -72) == "Fair")
        #expect(ConnectionCheckModel.strength(rssi: -80) == "Weak")
        #expect(ConnectionCheckModel.milliseconds(nil) == "-")
        #expect(ConnectionCheckModel.milliseconds(0.4) == "<1 ms")
        #expect(ConnectionCheckModel.milliseconds(13.6) == "14 ms")
    }

    // MARK: Packets

    @Test("A ping carries a checksum that adds up")
    func echoRequest() {
        let packet = ConnectionPackets.echoRequest(identifier: 0x1234, sequence: 2)
        #expect(packet[0] == 8)
        #expect(packet[1] == 0)
        #expect(Array(packet[4 ..< 8]) == [0x12, 0x34, 0, 2])
        #expect(ConnectionPackets.checksum(packet) == 0, "Summed with its own checksum, a packet comes to zero")
        #expect(ConnectionPackets.checksum([0xFF]) == ~UInt16(0xFF00), "An odd byte is padded")
    }

    @Test("Only the echo reply to this ping counts, with or without an IP header")
    func echoReply() {
        let reply: [UInt8] = [0, 0, 0, 0, 0x12, 0x34, 0, 2]
        let ipHeader: [UInt8] = [0x45] + Array(repeating: 0, count: 19)
        #expect(ConnectionPackets.isEchoReply(reply, sequence: 2))
        #expect(ConnectionPackets.isEchoReply(ipHeader + reply, sequence: 2))
        #expect(!ConnectionPackets.isEchoReply(ipHeader + reply, sequence: 3))
        #expect(!ConnectionPackets.isEchoReply([8] + reply.dropFirst(), sequence: 2), "A request isn't a reply")
        #expect(!ConnectionPackets.isEchoReply([0x45, 0, 0], sequence: 2))
        #expect(!ConnectionPackets.isEchoReply([], sequence: 2))
    }

    @Test("A DNS question names each label, and only its own answer counts")
    func dns() {
        let query = ConnectionPackets.dnsQuery(name: "apple.com", id: 0xBEEF)
        #expect(Array(query[0 ..< 4]) == [0xBE, 0xEF, 0x01, 0x00])
        #expect(Array(query[12...]) == [5] + Array("apple".utf8) + [3] + Array("com".utf8) + [0, 0, 1, 0, 1])
        var answer = query
        answer[2] |= 0x80
        #expect(ConnectionPackets.isDNSResponse(answer, id: 0xBEEF))
        #expect(!ConnectionPackets.isDNSResponse(query, id: 0xBEEF), "The question itself isn't an answer")
        #expect(!ConnectionPackets.isDNSResponse(answer, id: 0xBEEE))
        #expect(!ConnectionPackets.isDNSResponse([0xBE, 0xEF, 0x80], id: 0xBEEF))
    }

    @Test("Checks slow down once the Mac has been online for a few rounds")
    func steadyInterval() {
        #expect(ConnectionCheckModel.interval(afterGoodRounds: 0) == .seconds(30))
        #expect(ConnectionCheckModel.interval(afterGoodRounds: ConnectionCheckModel.roundsBeforeSteady - 1) == .seconds(30))
        #expect(ConnectionCheckModel.interval(afterGoodRounds: ConnectionCheckModel.roundsBeforeSteady) == .seconds(120))
        #expect(ConnectionCheckModel.interval(afterGoodRounds: 50) == .seconds(120))
    }
}
