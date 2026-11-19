//
//  ConnectionProbes.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreWLAN
import Darwin
import Foundation
import Network
import Synchronization
import SystemConfiguration

/// The Connection widget's checks: a ping to the router, a DNS question to
/// the network's DNS server and a fetch of Apple's captive-portal test page,
/// the one macOS itself uses to spot Wi-Fi sign-in pages.
///
/// None needs a permission. The ping uses a datagram ICMP socket, which macOS
/// allows without root, and the Wi-Fi signal is read without the network's
/// name, which would need Location access.
nonisolated enum ConnectionProbes {
    /// One full round of checks, run off the main thread.
    @concurrent
    static func read() async -> ConnectionReading {
        let network = networkInfo()
        let link = link(primaryInterface: network.primaryInterface)
        guard link != .none else {
            return ConnectionReading(link: .none, router: nil, routerMs: nil, dnsMs: nil, internet: .failed)
        }
        async let routerMs = blocking { network.router.flatMap { ping($0) } }
        async let dnsMs = blocking { network.dnsServer.flatMap { dnsTime(server: $0) } }
        async let internet = internet()
        return await ConnectionReading(link: link, router: network.router, routerMs: routerMs, dnsMs: dnsMs, internet: internet)
    }

    // MARK: The network

    nonisolated struct NetworkInfo: Sendable {
        var router: String?
        var dnsServer: String?
        var primaryInterface: String?
    }

    /// The router, the first DNS server and the interface carrying traffic,
    /// from the system's network state.
    static func networkInfo() -> NetworkInfo {
        guard let store = SCDynamicStoreCreate(nil, "Menubar.Connection" as CFString, nil, nil) else { return NetworkInfo() }
        let value = { (key: String) in SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] }
        let ipv4 = value("State:/Network/Global/IPv4")
        let ipv6 = value("State:/Network/Global/IPv6")
        let dns = value("State:/Network/Global/DNS")
        return NetworkInfo(
            router: ipv4?["Router"] as? String,
            dnsServer: (dns?["ServerAddresses"] as? [String])?.first,
            primaryInterface: (ipv4?["PrimaryInterface"] ?? ipv6?["PrimaryInterface"]) as? String
        )
    }

    static func link(primaryInterface: String?) -> ConnectionLink {
        guard let primaryInterface else { return .none }
        if let wifi = CWWiFiClient.shared().interface(), wifi.interfaceName == primaryInterface, wifi.powerOn() {
            return .wifi(rssi: wifi.rssiValue())
        }
        return .wired
    }

    // MARK: Ping

    /// The best of a few pings to an IPv4 address, in milliseconds, or nil
    /// when none is answered.
    static func ping(_ address: String, attempts: Int = 3, timeout: TimeInterval = 0.8) -> Double? {
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { return nil }
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard socket >= 0 else { return nil }
        defer { close(socket) }
        let identifier = UInt16.random(in: 1 ... .max)
        var best: Double?
        for sequence in 1 ... UInt16(max(attempts, 1)) {
            let packet = ConnectionPackets.echoRequest(identifier: identifier, sequence: sequence)
            let time = exchange(socket: socket, packet: packet, to: &target, timeout: timeout) {
                ConnectionPackets.isEchoReply($0, sequence: sequence)
            }
            if let time {
                best = min(best ?? time, time)
            }
        }
        return best
    }

    // MARK: DNS

    /// How long the DNS server takes to answer a question about apple.com,
    /// in milliseconds, or nil without an answer. The server will usually
    /// have it cached, so this is the time to reach the server itself.
    static func dnsTime(server: String, timeout: TimeInterval = 1.5) -> Double? {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_flags = AI_NUMERICHOST
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(server, "53", &hints, &info) == 0, let address = info else { return nil }
        defer { freeaddrinfo(info) }
        let socket = Darwin.socket(address.pointee.ai_family, SOCK_DGRAM, IPPROTO_UDP)
        guard socket >= 0 else { return nil }
        defer { close(socket) }
        for attempt in 0 ..< 2 {
            let id = UInt16.random(in: 1 ... .max)
            let query = ConnectionPackets.dnsQuery(name: "apple.com", id: id)
            if let time = exchange(socket: socket, packet: query, to: address.pointee.ai_addr, length: address.pointee.ai_addrlen, timeout: timeout / Double(attempt + 1), matches: {
                ConnectionPackets.isDNSResponse($0, id: id)
            }) {
                return time
            }
        }
        return nil
    }

    // MARK: Sockets

    private static func exchange(
        socket: Int32,
        packet: [UInt8],
        to target: inout sockaddr_in,
        timeout: TimeInterval,
        matches: ([UInt8]) -> Bool
    ) -> Double? {
        withUnsafePointer(to: &target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                exchange(socket: socket, packet: packet, to: address, length: socklen_t(MemoryLayout<sockaddr_in>.size), timeout: timeout, matches: matches)
            }
        }
    }

    /// Sends packet and waits up to timeout for a reply that matches,
    /// returning the round trip in milliseconds.
    private static func exchange(
        socket: Int32,
        packet: [UInt8],
        to address: UnsafePointer<sockaddr>?,
        length: socklen_t,
        timeout: TimeInterval,
        matches: ([UInt8]) -> Bool
    ) -> Double? {
        let start = DispatchTime.now().uptimeNanoseconds
        let deadline = start + UInt64(timeout * 1_000_000_000)
        guard sendto(socket, packet, packet.count, 0, address, length) == packet.count else { return nil }
        var buffer = [UInt8](repeating: 0, count: 1500)
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { return nil }
            let left = deadline - now
            var wait = timeval(tv_sec: Int(left / 1_000_000_000), tv_usec: Int32((left % 1_000_000_000) / 1000))
            setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
            let count = recv(socket, &buffer, buffer.count, 0)
            guard count > 0 else { return nil }
            if matches(Array(buffer[0 ..< count])) {
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }
        }
    }

    /// Runs blocking socket work on a background queue instead of a Swift
    /// concurrency thread, which mustn't be held up waiting.
    private static func blocking<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: work())
            }
        }
    }

    // MARK: The internet

    static let testHost = "captive.apple.com"

    /// Connects to Apple's test page and reads it: "Success" means the
    /// internet is reached, anything else is a sign-in page answering in its place.
    /// The time is the connection's handshake, one round trip.
    static func internet(timeout: TimeInterval = 4) async -> InternetResult {
        let connection = NWConnection(host: NWEndpoint.Host(testHost), port: 80, using: .tcp)
        let queue = DispatchQueue(label: "Menubar.Connection.internet")
        return await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let finish: @Sendable (InternetResult) -> Void = { result in
                once.resume(result)
                connection.cancel()
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.requestEstablishmentReport(queue: queue) { report in
                        let seconds = report?.handshakes.first?.handshakeRTT ?? report?.duration ?? 0
                        fetchTestPage(on: connection, ms: seconds * 1000, finish: finish)
                    }
                case .waiting, .failed, .cancelled:
                    finish(.failed)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(.failed) }
        }
    }

    private static func fetchTestPage(on connection: NWConnection, ms: Double, finish: @escaping @Sendable (InternetResult) -> Void) {
        let request = "GET /hotspot-detect.html HTTP/1.0\r\nHost: \(testHost)\r\nUser-Agent: CaptiveNetworkSupport\r\n\r\n"
        connection.send(content: Data(request.utf8), completion: .contentProcessed { error in
            if error != nil {
                finish(.failed)
            }
        })
        receive(on: connection, into: Data()) { page in
            guard let page else {
                finish(.failed)
                return
            }
            // A sign-in page may not even be UTF-8; anything unreadable isn't Apple's page.
            let text = String(bytes: page, encoding: .utf8) ?? ""
            finish(text.contains("<BODY>Success</BODY>") ? .reached(ms: ms) : .signInPage)
        }
    }

    /// Reads the answer until the server closes, up to 16 KB.
    private static func receive(on connection: NWConnection, into page: Data, done: @escaping @Sendable (Data?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, isComplete, error in
            var page = page
            if let data {
                page.append(data)
            }
            if isComplete || page.count >= 16384 {
                done(page)
            } else if error != nil {
                done(page.isEmpty ? nil : page)
            } else {
                receive(on: connection, into: page, done: done)
            }
        }
    }
}

/// Resumes a continuation once, whichever of several callbacks gets there first.
private nonisolated final class Once<Value: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<Value, Never>?>

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = Mutex(continuation)
    }

    func resume(_ value: Value) {
        continuation.withLock { continuation in
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}
