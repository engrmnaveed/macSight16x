// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// Connection identifiers, the direction rule, and a socket handle that never prints.
struct SmallRulesTests {
    @Test func `identifiers keep the base's first half, count in the second, and never repeat`() {
        var ids = ConnectionIDs(base: Fixture.idBase)
        let made = (0 ..< 1000).map { _ in ids.next() }
        #expect(Set(made).count == 1000)
        #expect(ids.issued == 1000)
        #expect(made[0].rawValue.uuidString == "5A3F0000-0000-4000-0000-000000000000")
        #expect(made[1].rawValue.uuidString == "5A3F0000-0000-4000-0000-000000000001")
        #expect(made[999].rawValue.uuidString == "5A3F0000-0000-4000-0000-0000000003E7")
        var again = ConnectionIDs(base: Fixture.idBase)
        #expect(again.next() == made[0])
    }

    /// A connection's local end, the listeners of its process, and the direction inferred.
    struct DirectionCase: Sendable {
        var local: Endpoint
        var listeners: [SocketReading]
        var direction: Direction

        init(_ local: Endpoint, _ listeners: [SocketReading], _ direction: Direction) {
            self.local = local
            self.listeners = listeners
            self.direction = direction
        }
    }

    static let directions: [DirectionCase] = [
        DirectionCase(Endpoint(address: Fixture.localAddress, port: 50000), [], .outbound),
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8080)],
            .inbound
        ),
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8080, on: Fixture.localAddress)],
            .inbound
        ),
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8080, on: .ipv4(192, 0, 2, 99))],
            .outbound
        ),
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8081)],
            .outbound
        ),
        // An IPv6 wildcard serves IPv4 only when the system says it speaks IPv4 too (a dual-stack listener).
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8080, on: .ipv6(high: 0, low: 0))],
            .outbound
        ),
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8080, on: .ipv6(high: 0, low: 0), isDualStack: true)],
            .inbound
        ),
        DirectionCase(
            Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 7), port: 8080),
            [Fixture.listening(1, port: 8080, on: .ipv6(high: 0, low: 0), isDualStack: true)],
            .inbound
        ),
        // An IPv4 wildcard never serves IPv6, and a dual-stack listener on one address serves that address only.
        DirectionCase(
            Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 7), port: 8080),
            [Fixture.listening(1, port: 8080)],
            .outbound
        ),
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.listening(1, port: 8080, on: .ipv6(high: 0x2001_0DB8_0000_0000, low: 9), isDualStack: true)],
            .outbound
        ),
        // A connected socket on the port is not a listener.
        DirectionCase(
            Endpoint(address: Fixture.localAddress, port: 8080),
            [Fixture.connected(1, local: 8080)],
            .outbound
        ),
    ]

    @Test(arguments: directions)
    func `inbound when the process listens on the connection's local port, outbound otherwise`(row: DirectionCase) {
        #expect(DirectionRule.direction(transport: .tcp, local: row.local, listeners: row.listeners) == row.direction)
    }

    @Test func `a listener of another transport does not make a connection inbound`() {
        let local = Endpoint(address: Fixture.localAddress, port: 8080)
        #expect(DirectionRule.direction(transport: .udp, local: local, listeners: [Fixture.listening(1, port: 8080)])
            == .outbound)
    }

    @Test func `a socket handle prints as a placeholder`() {
        let handle = SocketHandle(0xDEAD_BEEF)
        #expect("\(handle)" == "<socket handle>")
        #expect(!String(describing: Fixture.connected(0xDEAD_BEEF)).contains("3735928559"))
    }

    /// Every way Swift turns a value into text: printed, printed for debugging, dumped, and its reflection's children.
    static func everyText(of value: some Any) -> [String] {
        var dumped = ""
        dump(value, to: &dumped)
        let children = Mirror(reflecting: value).children.map { "\($0.label ?? "") \($0.value)" }
        return [String(describing: value), String(reflecting: value), dumped] + children
    }

    /// Whether a text shows a handle's value, in decimal or in hexadecimal.
    static func shows(_ value: UInt64, in text: String) -> Bool {
        text.contains(String(value)) || text.lowercased().contains(String(value, radix: 16))
    }

    @Test func `a socket handle prints, dumps and reflects as nothing of its value, alone or inside a reading`() {
        let value: UInt64 = 0x5A3F_9C21_7E44_B6D3
        let handle = SocketHandle(value)
        let reading = Fixture.connected(value)
        let identity = SocketIdentity(reading)
        for text in Self.everyText(of: handle) + Self.everyText(of: reading) + Self.everyText(of: identity as Any) {
            #expect(!Self.shows(value, in: text))
        }
        #expect(Mirror(reflecting: handle).children.isEmpty)
    }

    @Test func `a socket's identity is made only for a connected socket`() {
        #expect(SocketIdentity(Fixture.connected(3)) != nil)
        #expect(SocketIdentity(Fixture.listening(3, port: 80)) == nil)
        let unconnected = SocketReading(
            handle: SocketHandle(4),
            transport: .udp,
            local: Endpoint(address: Fixture.localAddress, port: 5353),
            state: .other
        )
        #expect(SocketIdentity(unconnected) == nil)
    }

    @Test func `a configuration's limit stays between one and one below the stream's limit`() {
        #expect(Fixture.configuration(limit: 0).openRecordLimit == 1)
        // One place of each subscriber's buffer is kept for the latest look a connection resync restates.
        #expect(Fixture.configuration(limit: 100_000).openRecordLimit == ProviderStream.openRecordLimit - 1)
        #expect(Fixture.configuration().openRecordLimit == 8189)
    }
}
