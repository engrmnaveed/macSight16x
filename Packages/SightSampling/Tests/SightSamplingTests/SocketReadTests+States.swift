// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// A socket's state before its version, and the direction a listener's record tells, on records as a review read them
/// live.
extension SocketReadTests {
    /// A TCP socket in the closed state as a review read it live: after a refused loopback connect, or a reset, the
    /// record says neither version (`insi_vflag` 0).
    static func closed(_ handle: UInt64, family: SocketRecord.Family) -> SocketRecord {
        Sockets.tcp(
            handle,
            state: .closed,
            local: Sockets.none,
            localPort: 0,
            remote: Sockets.none,
            remotePort: 0,
            family: family,
            saysIPv4: false,
            saysIPv6: false
        )
    }

    @Test func `a closed TCP socket is neither listener nor connection, whatever version it says, and no failure`() {
        for family in [SocketRecord.Family.ipv4, .ipv6] {
            let record = Self.closed(1, family: family)
            #expect((try? Self.reading(record).get())??.state == .other)
            var addressed = record
            addressed.saysIPv4 = true
            addressed.saysIPv6 = true
            addressed.remoteBytes = Sockets.v4(203, 0, 113, 10)
            addressed.remotePort = 443
            #expect((try? Self.reading(addressed).get())??.state == .other)
            let open = Sockets.tcp(2)
            let (read, _) = Self.read(Self.script([3: .success(.socket(record)), 4: .success(.socket(open))]))
            let sockets = read.sockets(of: Self.tool, limit: 10)
            guard case let .complete(list) = sockets.reading else {
                Issue.record("A closed socket made its process unreadable")
                continue
            }
            #expect(list.map(\.state) == [
                .other,
                .connected(remote: Endpoint(address: .ipv4(203, 0, 113, 10), port: 443)),
            ])
            #expect(sockets.unclassified == 0)
        }
    }

    /// A listener and the connections it accepted, with the fields a review read live from a wildcard IPv6 listener:
    /// the listener says both versions, an accepted IPv4 connection says IPv4 alone with its addresses in the last
    /// four bytes, and an accepted IPv6 connection says IPv6 alone. The test only reads these records; it binds
    /// nothing.
    enum DualStack {
        static let port: UInt16 = 8080
        static let loopback6: [UInt8] = .init(repeating: 0, count: 15) + [1]

        static func listener(_ handle: UInt64, alsoIPv4: Bool) -> SocketRecord {
            Sockets.tcp(
                handle,
                state: .listening,
                local: Sockets.none,
                localPort: port,
                remote: Sockets.none,
                remotePort: 0,
                family: .ipv6,
                saysIPv4: alsoIPv4,
                saysIPv6: true
            )
        }

        static let acceptedIPv4 = Sockets.tcp(
            11,
            local: Sockets.v4(127, 0, 0, 1),
            localPort: port,
            remote: Sockets.v4(127, 0, 0, 1),
            remotePort: 61000,
            family: .ipv6,
            saysIPv4: true,
            saysIPv6: false
        )

        static let acceptedIPv6 = Sockets.tcp(
            12,
            local: loopback6,
            localPort: port,
            remote: loopback6,
            remotePort: 61001,
            family: .ipv6,
            saysIPv4: false,
            saysIPv6: true
        )
    }

    @Test func `a dual-stack listener serves IPv4 and IPv6 connections; an IPv6-only one, IPv6 only`() throws {
        for alsoIPv4 in [true, false] {
            let listener = try #require(try Self.reading(DualStack.listener(10, alsoIPv4: alsoIPv4)).get())
            #expect(listener.state == .listening)
            for (record, isIPv4) in [(DualStack.acceptedIPv4, true), (DualStack.acceptedIPv6, false)] {
                let accepted = try #require(try Self.reading(record).get())
                #expect((accepted.local.address.family == .ipv4) == isIPv4)
                let direction = DirectionRule.direction(
                    transport: accepted.transport,
                    local: accepted.local,
                    listeners: [listener]
                )
                #expect(direction == (isIPv4 && !alsoIPv4 ? .outbound : .inbound), "IPv4 \(isIPv4), dual \(alsoIPv4)")
            }
        }
    }

    @Test func `the pass reports an IPv4 connection a dual-stack listener accepted as inbound`() {
        let (read, _) = Self.read(Self.script([
            3: .success(.socket(DualStack.listener(10, alsoIPv4: true))),
            4: .success(.socket(DualStack.acceptedIPv4)),
        ]))
        let sockets = read.sockets(of: Self.tool, limit: 10).reading
        var run = Run()
        let outcome = run.look(0, Fixture.findings([Fixture.facts(Self.tool)], sockets: [Self.tool: sockets]))
        let directions = outcome.connectionEvents.compactMap { event -> Observed<Direction>? in
            guard case let .appeared(connection) = event else { return nil }
            return connection.direction
        }
        #expect(directions == [.known(.inbound)])
        #expect(run.violations.isEmpty)
    }
}

extension SocketReadTests {
    @Test func `a socket record prints, dumps and reflects as nothing of its handle`() {
        let value: UInt64 = 0x5A3F_9C21_7E44_B6D3
        let record = Sockets.tcp(value)
        for text in SmallRulesTests.everyText(of: record) + SmallRulesTests.everyText(of: SocketLookup.socket(record)) {
            #expect(!SmallRulesTests.shows(value, in: text))
        }
    }
}
