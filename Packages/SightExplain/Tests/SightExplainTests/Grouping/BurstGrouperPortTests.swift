// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The far end a burst carries, for the detail strip's Port field (B4; views.md §13.12): the address and port of the
/// record that opened it, unchanged for the burst, as its destination is (the lead's ruling on M2-11's seventh piece).
struct BurstGrouperPortTests {
    static func endpoint(_ port: UInt16, _ last: UInt8 = 7) -> Observed<Endpoint> {
        .known(Endpoint(address: .ipv4(198, 51, 100, last), port: port))
    }

    static func bursts(_ remotes: [Observed<Endpoint>]) throws -> [Burst] {
        let (app, code) = try BurstGrouperTests.parts()
        var inputs: [BurstGrouper.Input] = []
        for (place, remote) in remotes.enumerated() {
            let start = Double(place) * 10
            try inputs.append(.connection(Flow.record(
                subject: app, destination: code, firstSeen: start, end: start + 2, remote: remote
            )))
        }
        return BurstGrouper.group(inputs + [Marks.watermark(500)])
    }

    @Test func `a connection's far end is its burst's`() throws {
        let bursts = try Self.bursts([Self.endpoint(443)])
        #expect(bursts.count == 1)
        #expect(bursts.first?.remote == Self.endpoint(443))
    }

    @Test func `connections to one far end give it`() throws {
        let bursts = try Self.bursts([Self.endpoint(443), Self.endpoint(443), Self.endpoint(443)])
        #expect(bursts.count == 1 && bursts.first?.connections == 3)
        #expect(bursts.first?.remote == Self.endpoint(443))
    }

    /// The burst keeps its first record's far end whatever a later connection of it reached, as its destination does.
    @Test(arguments: [
        [(443, 7), (22, 7)], [(22, 7), (443, 7)], [(443, 7), (443, 8)], [(80, 7), (443, 7), (8443, 9)],
    ] as [[(UInt16, UInt8)]])
    func `the burst keeps its first record's far end, unchanged`(ends: [(UInt16, UInt8)]) throws {
        let remotes = ends.map { Self.endpoint($0.0, $0.1) }
        let bursts = try Self.bursts(remotes)
        #expect(bursts.count == 1)
        #expect(bursts.first?.connections == ends.count)
        #expect(bursts.first?.remote == remotes.first)
    }

    /// A first record that gave no far end leaves the burst's not known, whatever a later one gave: never another's.
    @Test(arguments: [Observed<Endpoint>.unknown(.notReported), .unknown(.notCovered)])
    func `a first record with no far end gives none`(first: Observed<Endpoint>) throws {
        let bursts = try Self.bursts([first, Self.endpoint(443)])
        #expect(bursts.count == 1)
        #expect(bursts.first?.remote == first)
    }

    /// A later record of an open connection does not change it.
    @Test func `a later record of an open connection keeps the far end`() throws {
        let (app, code) = try BurstGrouperTests.parts()
        let id = ConnectionID()
        let remote = Self.endpoint(443)
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(id, subject: app, destination: code, firstSeen: 0, remote: remote)),
            .connection(Flow.record(
                id, subject: app, destination: code, firstSeen: 0, lastSeen: 5, remote: remote
            )),
            .connection(Flow.record(
                id, subject: app, destination: code, firstSeen: 0, lastSeen: 6, end: 6, remote: remote
            )),
            Marks.watermark(500),
        ])
        #expect(bursts.count == 1 && bursts.first?.connections == 1)
        #expect(bursts.first?.remote == remote)
    }

    /// Each burst has its own: two bursts to two services keep two far ends.
    @Test func `each burst has its own far end`() throws {
        let app = try #require(BurstGrouperTests.app)
        let first = try Places.service("code-host", host: "api.code.example")
        let second = try Places.service("mail-host", host: "imap.mail.example")
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(
                subject: app, destination: first, firstSeen: 0, end: 2, remote: Self.endpoint(443)
            )),
            .connection(Flow.record(
                subject: app, destination: second, firstSeen: 1, end: 3, remote: Self.endpoint(993, 8)
            )),
            Marks.watermark(500),
        ])
        #expect(bursts.count == 2)
        #expect(bursts.map(\.remote) == [Self.endpoint(443), Self.endpoint(993, 8)])
    }

    // MARK: A far end that disagrees with the destination

    /// A destination that is an address alone says where the connection went, so a far end that is another address is
    /// refused; the same address on any port, in its mapped form too, and any other naming, are not.
    @Test func `a far end that is another address than the destination's is refused`() throws {
        let app = try Subjects.observed("app-a")
        let address = try Places.address(.ipv4(203, 0, 113, 42))
        func make(_ remote: Observed<Endpoint>) throws -> ConnectionActivity {
            try Flow.record(subject: app, destination: address, firstSeen: 0, end: 1, remote: remote)
        }
        #expect(throws: InputRefusal.remoteDisagreesWithDestination) {
            try make(.known(Endpoint(address: .ipv4(203, 0, 113, 43), port: 443)))
        }
        #expect(throws: InputRefusal.remoteDisagreesWithDestination) {
            try make(.known(Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 1), port: 443)))
        }
        // The same address, on a port or in its IPv4-mapped form, agrees; so does a far end not known.
        #expect(throws: Never.self) { try make(.known(Endpoint(address: .ipv4(203, 0, 113, 42), port: 1))) }
        #expect(throws: Never.self) { try make(.known(Endpoint(address: .ipv4(203, 0, 113, 42), port: 65535))) }
        let mapped = InternetAddress.ipv6(high: 0, low: 0x0000_FFFF_CB00_712A)
        #expect(throws: Never.self) { try make(.known(Endpoint(address: mapped, port: 443))) }
        #expect(throws: Never.self) { try make(.unknown(.notReported)) }
        // A destination that names a host, a service or this Mac holds no address to disagree with.
        let host = try Places.host("files.code.example")
        #expect(throws: Never.self) {
            try Flow.record(
                subject: app, destination: host, firstSeen: 0, end: 1,
                remote: .known(Endpoint(address: .ipv4(203, 0, 113, 43), port: 443))
            )
        }
    }
}
