// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The remote port a burst carries, for the detail strip's Port field (B4; views.md §13.12): the port of the
/// connection that opened it, kept only while every connection that has been in the burst used it. A burst never reads
/// as one port when its connections used two, and never as a port when one of them has none to give.
struct BurstGrouperPortTests {
    static func bursts(ports: [Observed<UInt16>]) throws -> [Burst] {
        let (app, code) = try BurstGrouperTests.parts()
        var inputs: [BurstGrouper.Input] = []
        for (place, port) in ports.enumerated() {
            let start = Double(place) * 10
            try inputs.append(.connection(Flow.record(
                subject: app, destination: code, firstSeen: start, end: start + 2, port: port
            )))
        }
        return BurstGrouper.group(inputs + [Marks.watermark(500)])
    }

    @Test func `a connection's port is its burst's`() throws {
        let bursts = try Self.bursts(ports: [.known(443)])
        #expect(bursts.count == 1)
        #expect(bursts.first?.remotePort == .known(443))
    }

    @Test func `connections that used one port give that port`() throws {
        let bursts = try Self.bursts(ports: [.known(443), .known(443), .known(443)])
        #expect(bursts.count == 1)
        #expect(bursts.first?.connections == 3)
        #expect(bursts.first?.remotePort == .known(443))
    }

    /// Two ports in one burst is no port: the burst never reads as the first connection's alone.
    @Test(arguments: [
        [443, 22], [22, 443], [443, 443, 8443], [80, 443, 443],
    ] as [[UInt16]])
    func `connections that used two ports give no port`(ports: [UInt16]) throws {
        let bursts = try Self.bursts(ports: ports.map { .known($0) })
        #expect(bursts.count == 1)
        #expect(bursts.first?.remotePort == .unknown(.notReported))
    }

    /// A connection whose port is not known makes the burst's not known, wherever it comes.
    @Test(arguments: [
        [Observed<UInt16>.unknown(.notReported), .known(443)],
        [.known(443), .unknown(.notReported)],
        [.known(443), .known(443), .unknown(.notCovered)],
    ])
    func `a connection with no port known gives no port`(ports: [Observed<UInt16>]) throws {
        let bursts = try Self.bursts(ports: ports)
        #expect(bursts.count == 1)
        guard case .unknown = try #require(bursts.first).remotePort else {
            Issue.record("a port was given for connections of which one has none")
            return
        }
    }

    /// Nothing says a connection's port, so nothing says its burst's: never 0.
    @Test func `connections that give no port give none`() throws {
        let bursts = try Self.bursts(ports: [.unknown(.notReported), .unknown(.notReported)])
        guard case .unknown = try #require(bursts.first).remotePort else {
            Issue.record("a port was given where none was reported")
            return
        }
    }

    /// A port that is known stays the burst's while the connection that has it is open and reports again.
    @Test func `a later record of an open connection keeps the port`() throws {
        let (app, code) = try BurstGrouperTests.parts()
        let id = ConnectionID()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(id, subject: app, destination: code, firstSeen: 0, port: .known(443))),
            .connection(Flow.record(id, subject: app, destination: code, firstSeen: 0, lastSeen: 5, port: .known(443))),
            .connection(Flow.record(
                id, subject: app, destination: code, firstSeen: 0, lastSeen: 6, end: 6, port: .known(443)
            )),
            Marks.watermark(500),
        ])
        #expect(bursts.count == 1)
        #expect(bursts.first?.connections == 1)
        #expect(bursts.first?.remotePort == .known(443))
    }

    /// A burst the connections of which are another's, its port is its own: two bursts to two services keep two ports.
    @Test func `each burst has its own port`() throws {
        let app = try #require(BurstGrouperTests.app)
        let first = try Places.service("code-host", host: "api.code.example")
        let second = try Places.service("mail-host", host: "imap.mail.example")
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(subject: app, destination: first, firstSeen: 0, end: 2, port: .known(443))),
            .connection(Flow.record(subject: app, destination: second, firstSeen: 1, end: 3, port: .known(993))),
            Marks.watermark(500),
        ])
        #expect(bursts.count == 2)
        #expect(bursts.map(\.remotePort) == [.known(443), .known(993)])
    }
}
