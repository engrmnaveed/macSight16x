// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

struct ProcessEventTests {
    static let events: [ProcessEvent] = [
        .appeared(Sample.ownProcess),
        .changed(Sample.ownProcess),
        .exited(Sample.ownProcess.key, ProcessExit(time: Sample.seen.addingTimeInterval(30), isExact: true)),
        .gap(Sample.gap),
    ]

    @Test(arguments: events)
    func `an event survives coding unchanged`(event: ProcessEvent) throws {
        #expect(try Coding.throughJSON(event) == event)
        #expect(try Coding.throughPropertyList(event) == event)
    }

    @Test func `each event is coded with its kind`() throws {
        let kinds = try Self.events.map { try Coding.object($0)["kind"] as? String }
        #expect(kinds == ["appeared", "changed", "exited", "gap"])
    }

    @Test func `a gap says processes may have been missed between two times, and why`() {
        guard case let .gap(gap) = ProcessEvent.gap(Sample.gap) else {
            Issue.record("not a gap")
            return
        }
        #expect(gap.from == Sample.seen)
        #expect(gap.to == Sample.seen.addingTimeInterval(90))
        #expect(gap.reason == .notRunning)
    }

    @Test func `an event of a kind this version does not know does not decode`() throws {
        var object = try Coding.object(ProcessEvent.gap(Sample.gap))
        object["kind"] = "suspended"
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessEvent.self, from: object)
        }
    }

    @Test(arguments: events)
    func `an event with its payload left out does not decode`(event: ProcessEvent) throws {
        let object = try Coding.object(event)
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessEvent.self, from: ["kind": object["kind"] ?? "gap"])
        }
    }
}
