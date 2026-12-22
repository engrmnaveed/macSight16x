// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The facts of How much: an amount that is not known is never zero, and "the upload never left this Mac" is said only
/// when it is known.
struct InspectorAmountTests {
    typealias Span = ConnectionInspection.HoldSpan

    struct Held: Sendable, CustomTestStringConvertible {
        let outcome: HoldFacts.Outcome
        var sent: Observed<UInt64> = .known(0)
        var attempted: Observed<UInt64> = .known(1_200_000)
        let line: String

        var testDescription: String {
            "\(outcome): \(line)"
        }
    }

    static func held(_ held: Held, end: Observed<Date>?, ended: Bool = true) throws -> ConnectionInspection {
        let connection = try Inspections.connection(
            Places.host("files.drop.example"),
            bytes: held.sent.map { ByteCounts(sent: $0, received: 0) },
            hold: HoldFacts(id: HoldID(), attempted: held.attempted, outcome: held.outcome),
            ended: ended
        )
        return try Inspections.make(connection, hold: Span(start: .known(Inspections.heldFrom), end: end))
    }

    static let neverLeft = "0 bytes of 1.2 MB / The upload never left this Mac."

    @Test(arguments: [
        Held(outcome: .keptStoppedByYou, line: neverLeft),
        Held(outcome: .stoppedAtTimeout, line: neverLeft),
        // Let through and then sent nothing: what left is known, and that it was stopped is not so.
        Held(outcome: .allowedOnce, line: "0 bytes / It tried to send 1.2 MB."),
        Held(outcome: .allowedForSession, sent: .known(2_400_000), line: "2.4 MB / It tried to send 1.2 MB."),
        Held(outcome: .addedToScope, sent: .known(1_200_000), line: "1.2 MB / It tried to send 1.2 MB."),
        // Some went out before Sight held it.
        Held(outcome: .keptStoppedByYou, sent: .known(4000), line: "4.0 KB / It tried to send 1.2 MB."),
        Held(
            outcome: .keptStoppedByYou, sent: .unknown(.notReported),
            line: "Not known / It tried to send 1.2 MB."
        ),
        Held(
            outcome: .keptStoppedByYou, attempted: .unknown(.notReported),
            line: "0 bytes / Sight doesn't know how much it tried to send."
        ),
        Held(outcome: .keptStoppedByYou, attempted: .known(0), line: "0 bytes / It tried to send 0 bytes."),
        // More than any formatter shows.
        Held(
            outcome: .keptStoppedByYou, attempted: .known(.max),
            line: "0 bytes / Sight doesn't know how much it tried to send."
        ),
    ])
    func `a held connection's amount says what left, and what it tried to send`(_ held: Held) throws {
        let content = try Inspections.content(Self.held(held, end: .known(Inspections.heldUntil)))
        #expect(try content.lines(.sent) == [held.line])
    }

    @Test func `an amount that is not known is not known, and one still to come is not known yet`() throws {
        let host = try Places.host("files.drop.example")
        let unknown = try Inspections.content(Inspections.connection(host, bytes: .unknown(.notReported)))
        #expect(try unknown.lines(.sent) == ["Not known"])
        #expect(try unknown.lines(.received) == ["Not known"])
        #expect(try unknown.field(.sent).lines.map(\.isKnown) == [false])
        let open = try Inspections.content(Inspections.connection(host, ended: false), now: Inspections.heldFrom)
        #expect(try open.lines(.sent) == ["Not known yet"])
        let ended = try Inspections.content(Inspections.connection(host))
        #expect(try ended.lines(.sent) == ["1.0 KB"])
        #expect(try ended.lines(.received) == ["2.0 KB"])
        #expect(!ended.fields.amount.contains { $0.id == .heldFor })
    }

    @Test(arguments: [
        (24.0, "24 seconds"), (24.9, "24 seconds"), (1, "1 second"), (0.4, "Less than a second"),
        (0, "Less than a second"), (300, "5 min"), (3e10, "Not known"),
    ])
    func `a hold's length is in words, and never zero`(seconds: Double, expected: String) throws {
        // Still open, so that its own end bounds none of the lengths.
        let held = Held(outcome: .allowedOnce, line: "")
        let end = Inspections.heldFrom.addingTimeInterval(seconds)
        let inspection = try Self.held(held, end: .known(end), ended: false)
        #expect(try Inspections.content(inspection).lines(.heldFor) == [expected])
    }

    @Test func `a hold that waits has a length so far, and one with an end or an answer not known has none`() throws {
        let waiting = Held(outcome: .waiting, line: "")
        let now = Inspections.heldFrom.addingTimeInterval(12)
        let open = try Self.held(waiting, end: nil, ended: false)
        #expect(try Inspections.content(open, now: now).lines(.heldFor) == ["12 seconds so far"])
        #expect(try Inspections.content(open, now: now).lines(.sent) == ["Not known yet / It tried to send 1.2 MB."])
        #expect(try Inspections.content(open, now: now).path.verdict == .held)
        // The connection is over and no answer is known: it no longer waits.
        let over = try Inspections.content(Self.held(waiting, end: nil))
        #expect(try over.lines(.heldFor) == ["Not known"])
        #expect(over.path.verdict == .heldAnswerNotKnown)
        let stopped = Held(outcome: .keptStoppedByYou, line: "")
        #expect(try Inspections.content(Self.held(stopped, end: .unknown(.notReported))).lines(.heldFor)
            == ["Not known"])
        // A clock that reads earlier than the hold.
        #expect(try Inspections.content(open, now: Inspections.heldFrom.addingTimeInterval(-5)).lines(.heldFor)
            == ["Not known"])
    }
}
