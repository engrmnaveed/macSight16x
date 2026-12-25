// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

struct ProcessEventTests {
    /// The events that carry something.
    static let events: [ProcessEvent] = [
        .appeared(Sample.ownProcess),
        .changed(Sample.ownProcess),
        .exited(Sample.ownProcessExited),
        .gap(Sample.gap),
        .firstPassEnded(Sample.seen),
    ]

    @Test(arguments: events + [.resynchronized])
    func `an event survives coding unchanged`(event: ProcessEvent) throws {
        #expect(try Coding.throughJSON(event) == event)
        #expect(try Coding.throughPropertyList(event) == event)
    }

    @Test func `each event is coded with its kind`() throws {
        let kinds = try (Self.events + [.resynchronized]).map { try Coding.object($0)["kind"] as? String }
        #expect(kinds == ["appeared", "changed", "exited", "gap", "firstPassEnded", "resynchronized"])
        #expect(try Coding.object(ProcessEvent.resynchronized).keys.sorted() == ["kind"])
        #expect(try Coding.object(ProcessEvent.firstPassEnded(Sample.seen)).keys.sorted() == ["kind", "moment"])
    }

    @Test func `an exit whose record has no exit, or a running record that has one, is refused when encoding too`() {
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(ProcessEvent.exited(Sample.ownProcess))
        }
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(ProcessEvent.appeared(Sample.ownProcessExited))
        }
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(ProcessEvent.changed(Sample.ownProcessExited))
        }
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

    @Test func `an exit event carries the final record, with its exit and its last sighting`() throws {
        guard case let .exited(record) = ProcessEvent.exited(Sample.ownProcessExited) else {
            Issue.record("not an exit")
            return
        }
        #expect(record.key == Sample.ownProcess.key)
        let exit = try #require(record.exit)
        #expect(!exit.isExact)
        #expect(record.lastSeen <= exit.time)
        #expect(record.parent == Sample.ownProcess.parent)
        #expect(try Coding.object(ProcessEvent.exited(record)).keys.sorted() == ["kind", "process"])
    }

    @Test func `an exit event whose record has no exit does not decode`() throws {
        var object = try Coding.object(ProcessEvent.appeared(Sample.ownProcess))
        object["kind"] = "exited"
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessEvent.self, from: object)
        }
    }

    @Test(arguments: ["appeared", "changed"])
    func `a running event whose record has an exit does not decode`(kind: String) throws {
        var object = try Coding.object(ProcessEvent.exited(Sample.ownProcessExited))
        object["kind"] = kind
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessEvent.self, from: object)
        }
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
