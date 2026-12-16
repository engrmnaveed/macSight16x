// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

struct ConnectionEventTests {
    /// The events that carry something.
    static let events: [ConnectionEvent] = [
        .appeared(Sample.sampled),
        .updated(Sample.filteredOpen),
        .ended(Sample.sampledEnded),
        .gap(Sample.gap),
        .lookedAt(Sample.seen),
    ]

    @Test(arguments: events + [.resynchronized])
    func `an event survives coding unchanged`(event: ConnectionEvent) throws {
        #expect(try Coding.throughJSON(event) == event)
        #expect(try Coding.throughPropertyList(event) == event)
    }

    @Test func `each event is coded with its kind`() throws {
        let kinds = try (Self.events + [.resynchronized]).map { try Coding.object($0)["kind"] as? String }
        #expect(kinds == ["appeared", "updated", "ended", "gap", "looked", "resynchronized"])
        #expect(try Coding.object(ConnectionEvent.resynchronized).keys.sorted() == ["kind"])
        #expect(try Coding.object(ConnectionEvent.lookedAt(Sample.seen)).keys.sorted() == ["kind", "moment"])
    }

    @Test func `a look with no moment does not decode`() throws {
        var object = try Coding.object(ConnectionEvent.lookedAt(Sample.seen))
        object["moment"] = nil
        #expect(throws: DecodingError.self) {
            try Coding.decode(ConnectionEvent.self, from: object)
        }
    }

    @Test func `an end whose record has no end, or an open record that has one, is refused when encoding too`() {
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(ConnectionEvent.ended(Sample.sampled))
        }
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(ConnectionEvent.appeared(Sample.sampledEnded))
        }
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(ConnectionEvent.updated(Sample.filtered))
        }
    }

    @Test func `a gap says connections may have been missed between two times, and why`() throws {
        let event = ConnectionEvent.gap(Sample.gap)
        guard case let .gap(gap) = event else {
            Issue.record("not a gap")
            return
        }
        #expect(gap.from == Sample.seen)
        #expect(gap.to == Sample.seen.addingTimeInterval(90))
        #expect(gap.reason == .fellBehind)

        let object = try Coding.object(event)
        let coded = try #require(object["gap"] as? [String: Any])
        #expect(Set(coded.keys) == ["from", "to", "reason"])
    }

    @Test func `an end event carries the final record, with its end, its last sighting and its counts`() throws {
        guard case let .ended(record) = ConnectionEvent.ended(Sample.filtered) else {
            Issue.record("not an end")
            return
        }
        #expect(record.id == Sample.filtered.id)
        let end = try #require(record.end)
        #expect(end.isExact)
        #expect(record.lastSeen == end.time)
        #expect(record.bytes == .known(ByteCounts(sent: 1200, received: 48000)))
        #expect(try Coding.object(ConnectionEvent.ended(record)).keys.sorted() == ["connection", "kind"])
    }

    @Test func `an end event whose record has no end does not decode`() throws {
        var object = try Coding.object(ConnectionEvent.updated(Sample.sampled))
        object["kind"] = "ended"
        #expect(throws: DecodingError.self) {
            try Coding.decode(ConnectionEvent.self, from: object)
        }
    }

    @Test(arguments: ["appeared", "updated"])
    func `an open event whose record has an end does not decode`(kind: String) throws {
        var object = try Coding.object(ConnectionEvent.ended(Sample.sampledEnded))
        object["kind"] = kind
        #expect(throws: DecodingError.self) {
            try Coding.decode(ConnectionEvent.self, from: object)
        }
    }

    @Test func `an event of a kind this version does not know does not decode`() throws {
        var object = try Coding.object(ConnectionEvent.gap(Sample.gap))
        object["kind"] = "paused"
        #expect(throws: DecodingError.self) {
            try Coding.decode(ConnectionEvent.self, from: object)
        }
    }

    @Test(arguments: events)
    func `an event with its payload left out does not decode`(event: ConnectionEvent) throws {
        let object = try Coding.object(event)
        #expect(throws: DecodingError.self) {
            try Coding.decode(ConnectionEvent.self, from: ["kind": object["kind"] ?? "gap"])
        }
    }
}
