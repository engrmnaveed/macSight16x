// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightNet
import Testing

/// What one sample connection reports: when it appears, and once more only when a fact other than its last
/// sighting changes.
struct ConnectionLifeTests {
    /// A sample connection still open at "now".
    static let open: ObservedConnection = Day.scenario.connections.first { $0.end == nil }!

    /// A sample connection that ended.
    static let ended: ObservedConnection = Day.scenario.connections.first { $0.end != nil }!

    static func life(_ final: ObservedConnection, carrying bytes: ByteCounts) -> ConnectionLife {
        var record = final
        record.bytes = .known(bytes)
        return ConnectionLife(final: record, reported: record.firstSeen.addingTimeInterval(3))
    }

    @Test func `one still open that carried nothing appears and is not updated, since no fact changed`() {
        let life = Self.life(Self.open, carrying: ByteCounts(sent: 0, received: 0))
        #expect(life.changes.map(\.event) == [.appeared(life.record(at: Self.open.firstSeen))])
    }

    @Test func `one still open that carried something has its counts reported once, a few seconds in`() {
        let life = Self.life(Self.open, carrying: ByteCounts(sent: 10, received: 20))
        let reported = Self.open.firstSeen.addingTimeInterval(3)
        #expect(life.changes.map(\.event) == [
            .appeared(life.record(at: Self.open.firstSeen)), .updated(life.record(at: reported)),
        ])
        #expect(life.changes.map(\.time) == [Self.open.firstSeen, reported])
    }

    @Test func `one that ended appears with nothing carried and ends with its final record, whatever it carried`(
    ) throws {
        for bytes in [ByteCounts(sent: 0, received: 0), ByteCounts(sent: 10, received: 20)] {
            let life = Self.life(Self.ended, carrying: bytes)
            let end = try #require(life.final.end)
            #expect(life.changes.map(\.event) == [.appeared(life.record(at: Self.ended.firstSeen)), .ended(life.final)])
            #expect(life.changes.map(\.time) == [Self.ended.firstSeen, end.time])
        }
    }
}
