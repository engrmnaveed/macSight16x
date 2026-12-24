// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The destination's evidence key: made from the far end and the direction, held to `AddressClass`, and its bytes.
@Suite("Destination keys")
struct DestinationKeyTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        let remote: Endpoint
        let local: Endpoint
        let direction: Direction
        let bytes: [UInt8]

        var testDescription: String {
            what
        }
    }

    static let mappedLoopback = InternetAddress.ipv6(high: 0, low: 0xFFFF_7F00_0001)
    static let mappedDocumentation = InternetAddress.ipv6(high: 0, low: 0xFFFF_C633_6409)
    static let mappedUnspecified = InternetAddress.ipv6(high: 0, low: 0xFFFF_0000_0000)

    static let cases: [Case] = [
        Case(
            what: "outbound to an address",
            remote: Fixture.endpoint(Fixture.documentation4, 443),
            local: Fixture.local,
            direction: .outbound,
            bytes: [0x01, 203, 0, 113, 7]
        ),
        Case(
            what: "inbound from an address",
            remote: Fixture.endpoint(.ipv4(198, 51, 100, 20), 51000),
            local: Fixture.endpoint(.ipv4(192, 0, 2, 10), 22),
            direction: .inbound,
            bytes: [0x01, 198, 51, 100, 20]
        ),
        Case(
            what: "outbound to loopback: this Mac, by the port it reached",
            remote: Fixture.endpoint(.ipv4(127, 0, 0, 1), 8080),
            local: Fixture.endpoint(.ipv4(127, 0, 0, 1), 53000),
            direction: .outbound,
            bytes: [0x02, 0x1F, 0x90]
        ),
        Case(
            what: "inbound from loopback: this Mac, by its own port that was reached",
            remote: Fixture.endpoint(.ipv4(127, 0, 0, 1), 53000),
            local: Fixture.endpoint(.ipv4(127, 0, 0, 1), 8080),
            direction: .inbound,
            bytes: [0x02, 0x1F, 0x90]
        ),
        Case(
            what: "outbound to 0.0.0.0 reaches this Mac",
            remote: Fixture.endpoint(.ipv4(0, 0, 0, 0), 5432),
            local: Fixture.local,
            direction: .outbound,
            bytes: [0x02, 0x15, 0x38]
        ),
        Case(
            what: "inbound from 0.0.0.0 is the network",
            remote: Fixture.endpoint(.ipv4(0, 0, 0, 0), 68),
            local: Fixture.endpoint(.ipv4(192, 0, 2, 10), 67),
            direction: .inbound,
            bytes: [0x01, 0, 0, 0, 0]
        ),
        Case(
            what: "outbound to ::1",
            remote: Fixture.endpoint(.ipv6(high: 0, low: 1), 3000),
            local: Fixture.endpoint(.ipv6(high: 0, low: 1), 53001),
            direction: .outbound,
            bytes: [0x02, 0x0B, 0xB8]
        ),
        Case(
            what: "outbound to :: reaches this Mac",
            remote: Fixture.endpoint(.ipv6(high: 0, low: 0), 9),
            local: Fixture.local,
            direction: .outbound,
            bytes: [0x02, 0x00, 0x09]
        ),
        Case(
            what: "inbound from :: is the network",
            remote: Fixture.endpoint(.ipv6(high: 0, low: 0), 546),
            local: Fixture.endpoint(Fixture.documentation6, 547),
            direction: .inbound,
            bytes: [0x01] + Array(repeating: 0, count: 16)
        ),
        Case(
            what: "outbound to loopback written as an IPv4-mapped address",
            remote: Fixture.endpoint(mappedLoopback, 8080),
            local: Fixture.local,
            direction: .outbound,
            bytes: [0x02, 0x1F, 0x90]
        ),
        Case(
            what: "an IPv4-mapped address keys as the IPv4 address it carries",
            remote: Fixture.endpoint(mappedDocumentation, 443),
            local: Fixture.local,
            direction: .outbound,
            bytes: [0x01, 198, 51, 100, 9]
        ),
        Case(
            what: "inbound from 0.0.0.0 written as an IPv4-mapped address",
            remote: Fixture.endpoint(mappedUnspecified, 68),
            local: Fixture.local,
            direction: .inbound,
            bytes: [0x01, 0, 0, 0, 0]
        ),
        Case(
            what: "outbound to an IPv6 address",
            remote: Fixture.endpoint(Fixture.documentation6, 443),
            local: Fixture.local,
            direction: .outbound,
            bytes: [0x01, 0x20, 0x01, 0x0D, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
        ),
    ]

    @Test(arguments: cases, [true, false])
    func `the far end's key follows its address class and the direction`(_ item: Case, isInferred: Bool) throws {
        let key = DestinationKey.farEnd(
            remote: .known(item.remote),
            local: .known(item.local),
            direction: .known(item.direction),
            directionIsInferred: isInferred
        )
        #expect(key.value?.bytes == item.bytes)
        let thisMac = item.remote.address.addressClass.isThisMac(asFarEndOf: item.direction)
        #expect((key.value?.kind == .thisMac) == thisMac)
        #expect(try DestinationKey(bytes: item.bytes) == key.value)
    }

    /// The two ports of a loopback connection read as outbound, and the port it is known by: where the direction was
    /// inferred, and where the provider was told it.
    struct Ports: Sendable {
        let near: UInt16
        let far: UInt16
        let inferred: UInt16
        let told: UInt16
    }

    static let ports: [Ports] = [
        // A program's own request to a server on this Mac, and the server's side of it, read as its own request.
        Ports(near: 53000, far: 5432, inferred: 5432, told: 5432),
        Ports(near: 5432, far: 53000, inferred: 5432, told: 53000),
        // The first and the last that macOS gives out by itself, and the last that it does not.
        Ports(near: 5432, far: 49152, inferred: 5432, told: 49152),
        Ports(near: 5432, far: 65535, inferred: 5432, told: 65535),
        Ports(near: 5432, far: 49151, inferred: 49151, told: 49151),
        Ports(near: 49151, far: 53000, inferred: 49151, told: 53000),
        // Two ports that macOS gave out: nothing says which of them is the server's.
        Ports(near: 49152, far: 53000, inferred: 53000, told: 53000),
        // Two that were asked for.
        Ports(near: 5432, far: 8080, inferred: 8080, told: 8080),
        // No port at all is no server's.
        Ports(near: 0, far: 53000, inferred: 53000, told: 53000),
    ]

    /// A server's side of a loopback connection can be read as outbound. Its far port is then one that macOS picked for
    /// that one connection, and each of them would be a place of its own.
    @Test(arguments: ports, [InternetAddress.ipv4(127, 0, 0, 1), .ipv6(high: 0, low: 1), mappedLoopback])
    func `a server's side read as outbound goes by the server's port`(_ ports: Ports, address: InternetAddress) throws {
        for (sighted, port) in [(true, ports.inferred), (false, ports.inferred), (nil, ports.told)] {
            let facts = try Fixture.facts(
                remote: .known(Fixture.endpoint(address, ports.far)),
                local: .known(Fixture.endpoint(address, ports.near)),
                sighted: sighted
            )
            #expect(facts.destination == .known(.thisMac(port: port)))
        }
    }

    @Test func `the near port says nothing where it is not known, or where the far end is another Mac`() throws {
        let passing = Fixture.endpoint(.ipv4(127, 0, 0, 1), 53000)
        #expect(try Fixture.facts(remote: .known(passing), local: .unknown(.notReported)).destination
            == .known(.thisMac(port: 53000)))
        let elsewhere = Fixture.endpoint(Fixture.documentation4, 53000)
        #expect(try Fixture.facts(remote: .known(elsewhere), local: .known(Fixture.endpoint(.ipv4(192, 0, 2, 10), 22)))
            .destination == .known(.address(Fixture.documentation4)))
    }

    @Test func `with the direction not known, the address is the key, loopback included`() {
        for address in [InternetAddress.ipv4(127, 0, 0, 1), .ipv4(0, 0, 0, 0), Fixture.documentation4] {
            let key = DestinationKey.farEnd(
                remote: .known(Fixture.endpoint(address, 8080)),
                local: .known(Fixture.local),
                direction: .unknown(.notReported),
                directionIsInferred: true
            )
            #expect(key == .known(.address(address)))
        }
    }

    @Test func `an unknown far end gives an unknown key with its reason, a far end not kept the not-kept key`() {
        for reason in [UnknownCode.notCovered, .notReported] {
            let key = DestinationKey.farEnd(
                remote: .unknown(reason),
                local: .known(Fixture.local),
                direction: .known(.outbound),
                directionIsInferred: true
            )
            #expect(key == .unknown(reason))
        }
        let notKept = DestinationKey.farEnd(
            remote: .unknown(.notKept),
            local: .known(Fixture.local),
            direction: .known(.outbound),
            directionIsInferred: true
        )
        #expect(notKept == .known(.notKept))
        #expect(DestinationKey.notKept.bytes == [0x04])
    }

    @Test func `inbound from this Mac with its own port not known is not known, with that reason`() {
        let key = DestinationKey.farEnd(
            remote: .known(Fixture.endpoint(.ipv4(127, 0, 0, 1), 53000)),
            local: .unknown(.notReported),
            direction: .known(.inbound),
            directionIsInferred: true
        )
        #expect(key == .unknown(.notReported))
    }

    @Test func `a bound host keys on its bytes and reads back`() throws {
        let host = try HostName(written: "api.example.com")
        let key = DestinationKey.boundHost(host)
        #expect(key.kind == .boundHost)
        #expect(key.bytes == [0x03] + Array("api.example.com".utf8))
        #expect(try DestinationKey(bytes: key.bytes) == key)
    }

    @Test func `every first byte but the four kinds is refused`() {
        for first in 0 ... 255 where !(1 ... 4).contains(first) {
            #expect(Fixture.refuses(.malformedKey) { () throws(FlowValueRefusal) in
                try DestinationKey(bytes: [UInt8(first), 203, 0, 113, 7])
            }, "kind byte \(first)")
        }
    }

    static let malformed: [[UInt8]] = [
        [],
        [0x01],
        [0x01, 203, 0, 113],
        [0x01, 203, 0, 113, 7, 0],
        [0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 198, 51, 100, 9],
        [0x02, 0x1F],
        [0x02, 0x1F, 0x90, 0x00],
        [0x03],
        [0x03] + Array("API.example.com".utf8),
        [0x03] + Array("api.example.com.".utf8),
        [0x03] + Array("203.0.113.7".utf8),
        [0x04, 0x00],
    ]

    @Test(arguments: malformed)
    func `bytes that do not fit their kind, or a form the rule never writes, are refused`(_ bytes: [UInt8]) {
        #expect(Fixture.refuses(.malformedKey) { () throws(FlowValueRefusal) in
            try DestinationKey(bytes: bytes)
        })
    }

    @Test func `the not-kept key reads back`() throws {
        #expect(try DestinationKey(bytes: [0x04]) == .notKept)
        #expect(DestinationKey.notKept.kind == .notKept)
        #expect(DestinationKey.notKept.payload.isEmpty)
    }
}
