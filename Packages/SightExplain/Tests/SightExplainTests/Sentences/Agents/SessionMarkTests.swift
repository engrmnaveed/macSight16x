// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What stood out in a session, for its Network lane: first contacts, holds and stops, in the timeline's own words.
struct SessionMarkTests {
    static func marks(
        _ records: [Record],
        start: AgentRun.Start = .began(Clock.at(0)),
        knowing knowledge: DayKnowledge = .everything,
        isLastRead: Bool = false
    ) throws -> [SessionMark] {
        let inputs = try records.map { try $0.input } + [Marks.watermark(3000)]
        let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: start))
        let day = Ledgers.day(inputs, scope: scope, at: 3000)
        return SessionMark.all(
            in: inputs, of: day, knowing: knowledge, isLastRead: isLastRead, context: Sessions.context
        )
    }

    static func words(_ marks: [SessionMark]) -> [String] {
        marks.map(\.sentence.text)
    }

    static func new(_ name: String, at start: Double) throws -> Record {
        try Sessions.service(name).with {
            $0.firstSeen = start
            $0.end = start + 5
            $0.firstContact = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        }
    }

    static func held(_ outcome: HoldFacts.Outcome, at start: Double) throws -> Record {
        try Sessions.record(Places.host("files.drop.example"), sent: 0, received: 0).with {
            $0.firstSeen = start
            $0.end = nil
            $0.lastSeen = start + 1
            $0.verdict = .hold
            $0.reason = .scored
            $0.hold = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: outcome)
        }
    }

    @Test func `each first contact, hold and stop is a mark at its own time, oldest first`() throws {
        let stopped = try Sessions.record(Places.host("api.b.example"), sent: 0, received: 0).with {
            $0.firstSeen = 900
            $0.end = 900
            $0.verdict = .stop
            $0.reason = .never
        }
        let calm = try Sessions.service("GitHub")
        let marks = try Self.marks([stopped, Self.held(.waiting, at: 2000), calm, Self.new("Sentry", at: 100)])
        #expect(marks.map(\.notice) == [.new, .stopped, .held])
        #expect(marks.map(\.time) == [100, 900, 2000].map(Clock.at))
        #expect(marks.last?.sentence.text
            == "Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you.")
        #expect(try Self.marks([calm]).isEmpty)
    }

    /// The mark and Activity's line of the same connections are one sentence, by the verb of the same day. On a day of
    /// looks nothing is new, and a hold reads as it does there.
    @Test(arguments: [DayKnowledge.everything, .looks])
    func `a mark says what the timeline's line says`(knowledge: DayKnowledge) throws {
        let held = try Self.held(.waiting, at: 2000)
        let records = try knowledge == .looks ? [held] : [Self.new("Sentry", at: 100), held]
        let watermark = Marks.watermark(at: 3000)
        let inputs = try records.map { try $0.input } + [.watermark(watermark)]
        let lines = ConnectionTimeline.lines(
            of: BurstGrouper.group(inputs), at: watermark, depth: .glance, context: Sessions.context,
            verb: knowledge == .looks ? .connected : .talking
        )
        let marks = try Self.marks(records, knowing: knowledge)
        #expect(Self.words(marks) == lines.reversed().map(\.sentence.text))
        #expect(marks.map(\.time) == lines.reversed().map(\.time) && marks.count == records.count)
        #expect(knowledge.verb == (knowledge == .looks ? .connected : .talking))
    }

    /// The person may have answered since, so nothing on such a page asks them to.
    @Test func `on a page as it was last read no hold waits`() throws {
        let marks = try Self.marks([Self.held(.waiting, at: 2000)], isLastRead: true)
        #expect(Self.words(marks) == ["Held: Claude Code tried to send 1.2 MB to files.drop.example."])
        let kept = try Self.held(.keptStoppedByYou, at: 2000)
        #expect(try Self.words(Self.marks([kept], isLastRead: true)) == Self.words(Self.marks([kept])))
        #expect(try Self.words(Self.marks([kept])).first?.hasSuffix("You kept it stopped.") == true)
    }

    @Test func `only the session's are marked, and only since the page's time began`() throws {
        let app = try Actors.app("app-a")
        let other = try Self.new("Sentry", at: 100).with { $0.subject = app }
        // First written as another's, and given to the session by a later record: it is where the timeline's line is,
        // at that record's own moment (`BurstShare.init(moving:from:keepsFirstContact:)`).
        let late = try Self.new("Linear", at: 200)
        let first = late.with { $0.subject = app }.open(at: 201)
        #expect(try Self.marks([other, first, late]).map(\.time) == [Clock.at(205)])
        let before = try Self.new("Stripe", at: -100).with { $0.end = 50 }
        #expect(try Self.marks([before], start: .began(Clock.at(-500))).isEmpty)
    }

    /// A look can find a connection whose first contact is known. With no name it is of an address, which says nothing
    /// of whether the service was new; and "contacted" says that the session opened it, which no look sees. What was
    /// held or stopped is a mark on any day.
    @Test func `where names or amounts cannot be known nothing is new, and a hold is still a mark`() throws {
        let looked = try Sessions.sampled(LedgerWords.address(9, .notCovered), from: 100).with {
            $0.firstContact = try ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true))
        }
        let records = try [looked, Self.held(.waiting, at: 2000)]
        #expect(try Self.marks(records).map(\.notice) == [.new, .held])
        for knowledge in [
            DayKnowledge.looks,
            DayKnowledge(names: false, amounts: true, decisions: true),
            DayKnowledge(names: true, amounts: false, decisions: true),
        ] {
            let marks = try Self.marks(records, knowing: knowledge)
            #expect(marks.map(\.notice) == [.held])
            #expect(!Self.words(marks).contains { $0.contains("talked") || $0.contains("contacted") })
        }
    }

    @Test func `nothing of a mark is printed`() throws {
        let mark = try #require(Self.marks([Self.new("Sentry", at: 100)]).first)
        #expect(String(describing: mark) == SessionMark.placeholder)
        #expect(Mirror(reflecting: mark).children.isEmpty)
    }
}
