// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// Another account's connection in Activity (`decisions.md` #62 a; views.md §13.12): it is there to be seen, and the
/// person's policy decides nothing for it. So nothing the timeline draws or VoiceOver reads for it, at any depth, says
/// it was allowed, held or stopped, whatever its record holds, nor that it was a first contact, or was not; and its
/// sentence says whose it is. `BurstGrouperOtherAccountTests` (`SightExplain`) holds the same of every reason and every
/// outcome of a hold.
@Suite(.hangCeiling)
@MainActor
struct ActivityOtherAccountTests {
    typealias Base = ActivityFeedTests

    /// The words that tell of a decision.
    static let decisionWords = ["allow", "scope", "noted", "held", "stop", "waiting", "tried"]

    /// What the sample day's records say was decided, each verdict with its reason once, as a record that says it; and
    /// a hold with each way it ends and, last, as it waits, since that connection is open and would take a later one
    /// into its line.
    static func decisions(_ records: [ConnectionActivity]) -> [(record: ConnectionActivity, hold: HoldFacts.Outcome?)] {
        var seen: Set<String> = []
        let each = records.filter {
            seen.insert(String(describing: ($0.verdict, $0.reason, $0.hold == nil))).inserted
        }
        let outcomes = HoldFacts.Outcome.allCases.filter { $0 != .waiting } + [.waiting]
        let held = each.first { $0.hold != nil }
        return each.filter { $0.hold == nil }.map { ($0, nil) } + outcomes.compactMap { outcome in
            held.map { ($0, outcome) }
        }
    }

    /// The sample day's other-account connection, once for each decision, two minutes apart so that each is a line of
    /// its own, and still open while its hold waits; made by the person's program instead when `isPersons`, and with
    /// `contact` as the first contact each record tells of when it is given.
    static func inputs(
        isPersons: Bool = false,
        contact: ConnectionActivity.FirstContact? = nil
    ) throws -> [BurstGrouper.Input] {
        let records = try Base.activity().inputs(through: Base.scenario.now).compactMap { input in
            if case let .connection(record) = input {
                record
            } else {
                nil
            }
        }
        let sample = try #require(records.first { $0.subject.account == .another && $0.end != nil })
        let made = try decisions(records).enumerated().map { index, decided in
            let later = TimeInterval(index * 120) - 1200
            let end = sample.end.map { ConnectionEnd(time: $0.time.addingTimeInterval(later), isExact: $0.isExact) }
            return try ConnectionActivity(
                id: ConnectionID(),
                subject: Subject(
                    id: sample.subject.id, session: nil, kind: sample.subject.kind, name: sample.subject.name,
                    basis: sample.subject.basis, account: isPersons ? .person : .another
                ),
                tool: sample.tool, destination: sample.destination, remote: sample.remote,
                direction: sample.direction, bytes: sample.bytes,
                firstSeen: sample.firstSeen.addingTimeInterval(later), firstSeenIsStart: sample.firstSeenIsStart,
                lastSeen: sample.lastSeen.addingTimeInterval(later),
                end: decided.hold == .waiting ? nil : end,
                firstContact: contact ?? sample.firstContact,
                verdict: decided.record.verdict, reason: decided.record.reason,
                hold: decided.hold.map { HoldFacts(id: HoldID(), attempted: .known(12000), outcome: $0) },
                coverage: sample.coverage, interval: sample.interval
            )
        }
        return made.map { .connection($0) } + [.watermark(DemoActivity.watermark(at: Base.scenario.now))]
    }

    static func timeline(_ inputs: [BurstGrouper.Input], _ depth: Depth) async throws -> ActivityTimeline {
        let feed = ActivityFeed(
            source: ActivitySource { _ in inputs },
            context: Base.context,
            now: { Base.scenario.now }
        )
        return try #require(await ActivityTableFeedTests.read(feed, depth: depth))
    }

    /// Every word a timeline draws or VoiceOver reads for its lines and its rows, the open row's strip and the help
    /// tags among them.
    static func said(_ timeline: ActivityTimeline) -> [String] {
        func spoken(_ element: SpokenElement) -> [String] {
            [element.label, element.value, element.hint ?? ""]
        }
        func line(_ line: ActivityLine) -> [String] {
            [String(line.text.characters)]
                + spoken(ActivitySpoken.line(line, now: timeline.now, formatter: Base.formatter))
                + spoken(ActivitySpoken.stripSentence(line))
        }
        let rows = timeline.rows.flatMap { row in
            let cells: [ActivityCellText?] = [row.who, row.what, row.destination, row.destinationDetail]
            let help = ActivitySpoken.help(row)
            let fields = ActivityStripField.fields(row).flatMap { field in
                [field.spoken] + spoken(ActivitySpoken.stripField(field))
            }
            return cells.compactMap { $0.map { String($0.text.characters) } } + cells.compactMap { $0?.spoken }
                + [row.sent.text, row.received.text, row.verdictText]
                + spoken(ActivitySpoken.tableRow(row, now: timeline.now, formatter: Base.formatter))
                + [help.who, help.what, help.destination, help.host, help.verdict].compactMap(\.self)
                + fields + line(row.detail.sentence)
        }
        return timeline.lines.flatMap(line) + rows
    }

    @Test(arguments: Depth.allCases)
    func `nothing drawn or read for another account's connection says it was decided`(_ depth: Depth) async throws {
        let inputs = try Self.inputs()
        let timeline = try await Self.timeline(inputs, depth)
        #expect(timeline.eventCount == inputs.count - 1, "a line or a row for each, and none for the watermark")
        let said = Self.said(timeline)
        for word in Self.decisionWords {
            #expect(!said.contains { $0.lowercased().contains(word) }, "\(word)")
        }
        #expect((timeline.lines.map(\.notice) + timeline.rows.map(\.notice)).allSatisfy { $0 == nil })
        #expect(timeline.counts[.heldAndStopped] == 0, "none is under Held and stopped")
        if depth == .detail {
            #expect(timeline.rows.allSatisfy { $0.verdict == .notDecided && $0.verdictText == "Seen only" })
            let verdicts = timeline.rows.flatMap(ActivityStripField.fields).filter { $0.kind == .verdict }
            #expect(verdicts.count == timeline.rows.count && verdicts.allSatisfy { $0.spoken == "Seen only" })
        }
    }

    /// The same connections of the person's own program are told with those words, so the check above can fail.
    @Test func `the same connections of the person's own say what was decided`() async throws {
        let table = try await Self.timeline(Self.inputs(isPersons: true), .detail)
        let said = Self.said(table)
        for word in Self.decisionWords {
            #expect(said.contains { $0.lowercased().contains(word) }, "\(word)")
        }
        #expect((table.counts[.heldAndStopped] ?? 0) > 0)
        #expect(!table.rows.contains { $0.verdict == .notDecided })
    }

    // MARK: A first contact

    /// The words that tell of a first contact, or of there having been one before.
    static let firstContactWords = ["new", "first contact", "first time", "first seen 9", "seen before"]

    /// What the records say of a first contact: one for both, one for the program alone, and none.
    static func contacts() throws -> [ConnectionActivity.FirstContact] {
        try [
            .init(forActor: .known(true), forMac: .known(true)),
            .init(forActor: .known(true), forMac: .known(false)),
            .init(forActor: .known(false), forMac: .known(false)),
        ]
    }

    @Test(arguments: Depth.allCases)
    func `nothing drawn or read for another account's connection tells of a first contact`(
        _ depth: Depth
    ) async throws {
        for contact in try Self.contacts() {
            let timeline = try await Self.timeline(Self.inputs(contact: contact), depth)
            let said = Self.said(timeline)
            #expect(!said.isEmpty)
            for word in Self.firstContactWords {
                #expect(!said.contains { $0.lowercased().contains(word) }, "\(word)")
            }
            #expect((timeline.lines.map(\.notice) + timeline.rows.map(\.notice)).allSatisfy { $0 == nil })
            #expect(timeline.counts[.new] == 0, "none is under New")
            let fields = timeline.rows.flatMap(ActivityStripField.fields).filter { $0.kind == .firstSeen }
            #expect(fields.count == timeline.rows.count && fields.allSatisfy { $0.spoken == "Not known" })
        }
    }

    /// The same connections of the person's own program are told with those words, so the check above can fail.
    @Test func `the same connections of the person's own tell of a first contact`() async throws {
        var said: [String] = []
        var new = 0
        for contact in try Self.contacts() {
            for depth in [Depth.glance, .detail] {
                let timeline = try await Self.timeline(Self.inputs(isPersons: true, contact: contact), depth)
                said += Self.said(timeline)
                new += timeline.counts[.new] ?? 0
            }
        }
        for word in Self.firstContactWords {
            #expect(said.contains { $0.lowercased().contains(word) }, "\(word)")
        }
        #expect(new > 0)
    }

    // MARK: Whose it is, and where it went

    /// A line at 1× and 16×, and the open row's sentence at 4×, drawn and read: whose the program is, and its address
    /// as it is, never as one that Sight doesn't recognize, which marks a destination worth a look.
    @Test(arguments: Depth.allCases)
    func `its sentence says whose it is and names the address plainly`(_ depth: Depth) async throws {
        let timeline = try await Self.timeline(Self.inputs(), depth)
        let sentences = timeline.lines + timeline.rows.map(\.detail.sentence)
        #expect(!sentences.isEmpty)
        for sentence in sentences {
            let label = ActivitySpoken.stripSentence(sentence).label
            for words in [String(sentence.text.characters), sentence.spoken, label] {
                #expect(words.contains("sync-helper, in another account on this Mac, "), "\(words)")
                #expect(words.contains(" 192.0.2.17"), "\(words)")
            }
        }
        #expect(!Self.said(timeline).contains { $0.contains("recognize") || $0.contains("name yet") })
    }
}
