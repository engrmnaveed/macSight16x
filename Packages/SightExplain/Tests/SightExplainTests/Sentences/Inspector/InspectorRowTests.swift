// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The inspector and a row of the same connection, made from one record and one set of gaps in observing: they say the
/// same, wherever a gap falls, and neither says more than Sight knows (hard rule 12).
struct InspectorRowTests {
    /// Where the gaps fall beside the connection, which was first seen at 09:40:07 and is over, or last seen, at
    /// 09:40:31 at the latest.
    enum Gaps: String, CaseIterable, Sendable {
        case none, before, atItsStart, inside, beforeAndInside, rightAfter, after, ofTheProcesses

        func made() throws -> [StreamGap] {
            let inside = (from: SampleTime.at(9, 40, 15), to: SampleTime.at(9, 40, 20))
            return switch self {
            case .none: []
            case .before: try [Self.gap(SampleTime.at(9, 30), SampleTime.at(9, 35))]
            case .atItsStart: try [Self.gap(Inspections.heldFrom, inside.to)]
            case .inside: try [Self.gap(inside.from, inside.to)]
            case .beforeAndInside: try Self.before.made() + Self.inside.made()
            case .rightAfter: try [Self.gap(SampleTime.at(9, 40, 50), SampleTime.at(9, 41))]
            case .after: try [Self.gap(SampleTime.at(9, 45), SampleTime.at(9, 55))]
            case .ofTheProcesses: try [Self.gap(inside.from, inside.to, stream: .processes)]
            }
        }

        static func gap(_ from: Date, _ to: Date, stream: StreamKind = .connections) throws -> StreamGap {
            try StreamGap(
                stream: stream,
                gap: #require(ObservationGap(from: from, to: to, reason: .fellBehind))
            )
        }
    }

    /// A connection to compare the two on, with the facts a line's words are chosen by.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var outcome: HoldFacts.Outcome?
        var verdict: Verdict?
        var sent: Observed<UInt64> = .known(1_200_000)
        var received: UInt64 = 3_400_000
        var lastSeen = Inspections.heldUntil
        var isOver = true
        var interval: Duration?
        var direction = Direction.outbound
        var isFirstContact = false
        var attempted: Observed<UInt64> = .known(1_200_000)

        func record() throws -> ConnectionActivity {
            let isFirst = Observed.known(isFirstContact)
            return try ConnectionActivityTests.activity(
                subject: Subjects.registered("Claude Code"),
                tool: .named(ObservedString("curl")),
                destination: Places.host("api.code.example"),
                direction: .known(direction),
                bytes: sent.map { ByteCounts(sent: $0, received: received) },
                firstSeen: Inspections.heldFrom,
                lastSeen: lastSeen,
                end: isOver ? ConnectionEnd(time: lastSeen, isExact: true) : nil,
                firstContact: ConnectionActivity.FirstContact(forActor: isFirst, forMac: isFirst),
                verdict: verdict ?? outcome.map { $0 == .waiting ? .hold : $0.isStopped ? .stop : .pass },
                hold: outcome.map { HoldFacts(id: HoldID(), attempted: attempted, outcome: $0) },
                interval: interval
            )
        }

        func inspection(of record: ConnectionActivity) throws -> ConnectionInspection {
            let start = Observed.known(record.firstSeen)
            let span: ConnectionInspection.HoldSpan? = switch outcome {
            case nil: nil
            case .waiting?: try .init(start: start, end: nil)
            case _?: try .init(start: start, end: .known(record.lastSeen))
            }
            return try Inspections.make(record, hold: span)
        }
    }

    static let cases: [Case] = [
        Case(testDescription: "sent and received"),
        Case(testDescription: "sent alone", received: 0),
        Case(testDescription: "received alone", sent: .known(0)),
        Case(testDescription: "nothing", sent: .known(0), received: 0),
        Case(testDescription: "no counts", sent: .unknown(.notReported)),
        Case(testDescription: "an inbound one", direction: .inbound),
        Case(testDescription: "a first contact", isFirstContact: true),
        Case(testDescription: "noted", verdict: .note),
        Case(testDescription: "stopped", verdict: .stop, sent: .known(0), received: 0),
        Case(testDescription: "open, seen since", isOver: false),
        Case(testDescription: "open, seen at its start", lastSeen: Inspections.heldFrom, isOver: false),
        Case(
            testDescription: "open, looked at every five seconds",
            lastSeen: Inspections.heldFrom, isOver: false, interval: .seconds(5)
        ),
        Case(testDescription: "held", outcome: .waiting, sent: .known(0), received: 0, isOver: false),
        Case(
            testDescription: "held, seen at its start",
            outcome: .waiting, sent: .known(0), received: 0, lastSeen: Inspections.heldFrom, isOver: false
        ),
        Case(testDescription: "held, over with no answer", outcome: .waiting, sent: .known(0), received: 0),
        Case(testDescription: "kept stopped", outcome: .keptStoppedByYou, sent: .known(0), received: 0),
        Case(testDescription: "kept stopped after some went out", outcome: .keptStoppedByYou, sent: .known(4000)),
        Case(
            testDescription: "kept stopped, how much not known",
            outcome: .keptStoppedByYou, sent: .known(0), received: 0, attempted: .unknown(.notReported)
        ),
        Case(testDescription: "stopped at the timeout", outcome: .stoppedAtTimeout, sent: .known(0), received: 0),
        Case(testDescription: "allowed once", outcome: .allowedOnce),
        Case(testDescription: "allowed for the session", outcome: .allowedForSession, sent: .known(0), received: 0),
        Case(testDescription: "added to its scope", outcome: .addedToScope),
    ]

    // MARK: One record, one set of gaps

    /// The 4× row's cells and the 16× sentence every line has, against the inspector's.
    static func expectAgreement(
        _ content: InspectorContent,
        with record: ConnectionActivity,
        gaps: [StreamGap],
        now: Date = SampleTime.now
    ) throws {
        let context = try Inspections.context()
        let watermark = SampleTime.watermark(now)
        let inputs = [.connection(record)] + gaps.map(BurstGrouper.Input.gap) + [.watermark(watermark)]
        let bursts = BurstGrouper.group(inputs)
        let burst = try #require(bursts.count == 1 ? bursts.first : nil, "\(bursts.count) lines")
        let row = try #require(ConnectionRow(burst, session: nil, context: context))
        let sentence = Sentence.connection(burst, at: watermark, depth: .inspect, context: context)
        #expect(content.summary == sentence)
        #expect(content.path.verdict == row.verdict)
        // Both begin with the one count. A held upload of which nothing left is "0 of 1.2 MB" in the row, whose words
        // the inspector never takes for its count: it says "0 bytes of 1.2 MB", never "0 of 1.2 MB of 1.2 MB".
        let sent = try #require(content.field(.sent).lines.first).text.text
        let count = AmountCell.sentCount(burst, formatter: context.formatter).text
        #expect(sent == count || sent == "\(count) of 1.2 MB")
        if row.sent.text != count {
            #expect(row.sent.text == "0 of 1.2 MB" && count == "0 bytes")
            #expect(try content.lines(.sent).joined().contains("1.2 MB"))
        }
        #expect(try #require(content.field(.received).lines.first).text.text == row.received.text)
        // "0 bytes of 1.2 MB" and "The upload never left this Mac." only beside "Nothing was sent."
        let neverLeft = try content.lines(.sent).contains { $0.hasSuffix("The upload never left this Mac.") }
        #expect(!neverLeft || content.summary.text.hasSuffix("Nothing was sent."))
    }

    @Test(arguments: cases, Gaps.allCases)
    func `the inspector says what a row of the same connection says`(_ sample: Case, _ gaps: Gaps) throws {
        let record = try sample.record()
        let gaps = try gaps.made()
        let content = try Inspections.content(sample.inspection(of: record), gaps: gaps)
        try Self.expectAgreement(content, with: record, gaps: gaps)
    }

    /// The two forms of one fact, side by side, for a hold that waits, one that ended in a stop and one let through.
    @Test(arguments: [
        ("held", "Not known yet", "Not known yet / It tried to send 1.2 MB."),
        ("held, over with no answer", "0 bytes", "0 bytes / It tried to send 1.2 MB."),
        ("kept stopped", "0 of 1.2 MB", "0 bytes of 1.2 MB / The upload never left this Mac."),
        ("stopped at the timeout", "0 of 1.2 MB", "0 bytes of 1.2 MB / The upload never left this Mac."),
        ("kept stopped after some went out", "4.0 KB", "4.0 KB / It tried to send 1.2 MB."),
        ("allowed for the session", "0 bytes", "0 bytes / It tried to send 1.2 MB."),
    ])
    func `a held upload is said once in the row and once in the inspector`(
        name: String,
        row: String,
        inspector: String
    ) throws {
        let sample = try #require(Self.cases.first { $0.testDescription == name })
        let record = try sample.record()
        let bursts = BurstGrouper.group([.connection(record), .watermark(SampleTime.watermark(SampleTime.now))])
        let burst = try #require(bursts.first)
        let cells = try #require(try ConnectionRow(burst, session: nil, context: Inspections.context()))
        #expect(cells.sent.text == row)
        #expect(try Inspections.content(sample.inspection(of: record)).lines(.sent) == [inspector])
    }

    // MARK: In words

    @Test func `a connection last seen before a gap was last seen talking, and is not talking now`() throws {
        let sample = Case(testDescription: "", lastSeen: Inspections.heldFrom, isOver: false)
        let inspection = try sample.inspection(of: sample.record())
        let after = try Inspections.content(inspection, gaps: Gaps.after.made())
        #expect(after.summary.text
            == "Claude Code, through curl, was last seen talking to api.code.example 21 min ago.")
        for gaps in [Gaps.none, .before, .ofTheProcesses] {
            let content = try Inspections.content(inspection, gaps: gaps.made())
            #expect(content.summary.text == "Claude Code, through curl, is talking to api.code.example.", "\(gaps)")
        }
    }

    @Test func `a hold with a gap inside says at least, and never that nothing was sent`() throws {
        let sample = Case(testDescription: "", outcome: .keptStoppedByYou, sent: .known(0), received: 0)
        let inspection = try sample.inspection(of: sample.record())
        let summary = "Claude Code, through curl, tried to send at least 1.2 MB to api.code.example. "
            + "Sight held a connection and you kept it stopped."
        for gaps in [Gaps.inside, .atItsStart, .beforeAndInside] {
            let content = try Inspections.content(inspection, gaps: gaps.made())
            #expect(content.summary.text == summary, "\(gaps)")
            #expect(try content.lines(.sent) == ["Not known / It tried to send at least 1.2 MB."], "\(gaps)")
            #expect(try content.lines(.received) == ["Not known"], "\(gaps)")
            #expect(try content.field(.sent).lines.first?.isKnown == false, "\(gaps)")
        }
        for gaps in [Gaps.none, .before, .after, .ofTheProcesses] {
            let content = try Inspections.content(inspection, gaps: gaps.made())
            #expect(content.summary.text.hasSuffix("you kept it stopped. Nothing was sent."), "\(gaps)")
            let sent = ["0 bytes of 1.2 MB / The upload never left this Mac."]
            #expect(try content.lines(.sent) == sent, "\(gaps)")
        }
    }

    /// The same rule for a connection nothing held: no record says that its counts are the system's own total.
    @Test func `an amount counted across a gap is at least, whatever the policy did`() throws {
        let sent = Case(testDescription: "", received: 0)
        let nothing = Case(testDescription: "", sent: .known(0), received: 0)
        for (gaps, isAcross) in [(Gaps.none, false), (.before, false), (.after, false), (.inside, true)] {
            let one = try Inspections.content(sent.inspection(of: sent.record()), gaps: gaps.made())
            let least = isAcross ? "at least " : ""
            #expect(one.summary.text == "Claude Code, through curl, sent \(least)1.2 MB to api.code.example.")
            #expect(try one.lines(.sent) == [isAcross ? "At least 1.2 MB" : "1.2 MB"], "\(gaps)")
            let other = try Inspections.content(nothing.inspection(of: nothing.record()), gaps: gaps.made())
            #expect(other.summary.text == (isAcross ? "Claude Code, through curl, talked to api.code.example."
                    : "Claude Code, through curl, made a connection to api.code.example. "
                    + "Nothing was sent or received."), "\(gaps)")
            // "At least 0 bytes" says nothing and reads as zero, so nothing counted across a gap is not known.
            for field in [InspectorField.Fact.sent, .received] {
                #expect(try other.lines(field) == [isAcross ? "Not known" : "0 bytes"], "\(gaps)")
            }
        }
    }

    /// The one case where the inspector and the timeline's own line differ, stated in views.md §15.7: the timeline read
    /// the connection before it was held, so it knows that the gap was not inside the hold. The inspector has the last
    /// record alone, and says less, never more.
    @Test func `a gap between a connection's start and its hold leaves the inspector saying less`() throws {
        let sample = Case(testDescription: "", outcome: .keptStoppedByYou, sent: .known(0), received: 0)
        let last = try sample.record()
        let first = try Self.record(like: last, lastSeen: SampleTime.at(9, 40, 10), hold: nil)
        let held = try Self.record(
            like: last, lastSeen: SampleTime.at(9, 40, 25),
            hold: HoldFacts(id: #require(last.hold).id, attempted: .known(1_200_000), outcome: .waiting)
        )
        let gaps = try Gaps.inside.made()
        let watermark = SampleTime.watermark(SampleTime.now)
        let inputs = [first, held, last].map(BurstGrouper.Input.connection) + gaps.map(BurstGrouper.Input.gap)
        let lines = BurstGrouper.group(inputs + [.watermark(watermark)]).filter { $0.connections > 0 }
        let line = try #require(lines.count == 1 ? lines.first : nil)
        let context = try Inspections.context()
        let content = try Inspections.content(sample.inspection(of: last), gaps: gaps)
        #expect(Sentence.connection(line, at: watermark, depth: .inspect, context: context)?.text
            == "Claude Code, through curl, tried to send 1.2 MB to api.code.example. "
            + "Sight held the connection and you kept it stopped.")
        #expect(content.summary.text
            == "Claude Code, through curl, tried to send at least 1.2 MB to api.code.example. "
            + "Sight held a connection and you kept it stopped.")
        #expect(try content.lines(.sent) == ["Not known / It tried to send at least 1.2 MB."])
        #expect(AmountCell.sent(line, formatter: context.formatter).text == "Not known")
    }

    /// An earlier record of a connection, still open.
    static func record(
        like last: ConnectionActivity,
        lastSeen: Date,
        hold: HoldFacts?
    ) throws -> ConnectionActivity {
        try ConnectionActivity(
            id: last.id, subject: last.subject, tool: last.tool, destination: last.destination, remote: last.remote,
            direction: last.direction, bytes: last.bytes, firstSeen: last.firstSeen, firstSeenIsStart: true,
            lastSeen: lastSeen, end: nil, firstContact: last.firstContact, verdict: hold == nil ? nil : .hold,
            reason: nil, hold: hold, coverage: last.coverage, interval: nil
        )
    }

    @Test func `a hold that waits with a gap inside says at least`() throws {
        let sample = Case(testDescription: "", outcome: .waiting, sent: .known(0), received: 0, isOver: false)
        let inspection = try sample.inspection(of: sample.record())
        let content = try Inspections.content(inspection, gaps: Gaps.inside.made())
        let summary = "Claude Code, through curl, tried to send at least 1.2 MB to api.code.example. "
            + "Sight held a connection and is waiting for you."
        #expect(content.summary.text == summary)
        #expect(try content.lines(.sent) == ["Not known yet / It tried to send at least 1.2 MB."])
    }
}
