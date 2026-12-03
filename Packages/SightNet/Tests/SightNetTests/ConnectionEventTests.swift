// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

struct ConnectionEventTests {
    static let events: [ConnectionEvent] = [
        .appeared(Sample.sampled),
        .updated(Sample.filtered),
        .ended(Sample.sampled.id, ConnectionEnd(time: Sample.seen.addingTimeInterval(10), isExact: false)),
        .gap(Sample.gap),
    ]

    @Test(arguments: events)
    func `an event survives coding unchanged`(event: ConnectionEvent) throws {
        #expect(try Coding.throughJSON(event) == event)
        #expect(try Coding.throughPropertyList(event) == event)
    }

    @Test func `each event is coded with its kind`() throws {
        let kinds = try Self.events.map { try Coding.object($0)["kind"] as? String }
        #expect(kinds == ["appeared", "updated", "ended", "gap"])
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

    @Test func `an end event names the connection and says whether the time is exact`() {
        let end = ConnectionEnd(time: Sample.seen, isExact: false)
        guard case let .ended(id, reported) = ConnectionEvent.ended(Sample.sampled.id, end) else {
            Issue.record("not an end")
            return
        }
        #expect(id == Sample.sampled.id)
        #expect(!reported.isExact)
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
