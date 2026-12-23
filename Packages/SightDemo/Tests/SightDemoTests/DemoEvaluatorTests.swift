// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import SightPolicy
import Testing

/// The policy evaluator, run over the whole sample day, gives what the day states (`EvaluatedDay`).
///
/// Demo mode runs no evaluator: its decisions are data (`SamplePolicy`). So a change to the evaluator, to a preset, to
/// the registry or to a sample table that would make the two disagree fails here, and the sample day never shows a
/// decision the product would not have made. Where the two do differ is in what was noticed beside a decision, in the
/// four ways `docs/engineering/architecture.md` §15.1 names.
struct DemoEvaluatorTests {
    // MARK: - The whole day

    /// The verdict, the reason, whose scope decided and what that scope does with something new, at the moment each
    /// connection began.
    @Test func `every connection gets the verdict and the reason the day states`() throws {
        let day = try EvaluatedDay.standard()
        #expect(day.asked.count == Day.scenario.connections.count + SampleDay.otherAccountConnections.count)
        #expect(Set(day.asked.map(\.connection)).count == day.asked.count)
        for asked in day.asked {
            let stated = try day.stated(asked)
            let given = try day.evaluation(of: asked)
            #expect(given.decision.verdict == stated.verdict, "\(asked.label)")
            #expect(given.decision.reason == stated.reason, "\(asked.label)")
            #expect(given.decision.scope == day.demo.scope(of: asked.actor)?.id, "\(asked.label)")
            #expect(given.decision.onNew == stated.onNew, "\(asked.label)")
            #expect(DecisionFacts.History(given.signals) == stated.history, "\(asked.label)")
            #expect(given.decision.isConfirmed, "\(asked.label)")
            #expect(given.decision.outer == nil && stated.outer == nil, "\(asked.label)")
            #expect(given.decision.rule == nil && given.decision.grant == nil, "\(asked.label)")
        }
    }

    // MARK: - What was noticed

    /// What the day states of what was noticed and the evaluator does not give, and the other way round.
    static func differences(
        _ asked: EvaluatedDay.Asked,
        in day: EvaluatedDay,
        sent: UInt64 = 0
    ) throws -> (ahead: [DecisionSignal.Fact], unsaid: [DecisionSignal.Fact]) {
        let stated = try day.stated(asked).signals
        let given = try DecisionSignal.signals(day.evaluation(of: asked, sent: sent).signals)
        // Each fact the day states alone has the points the policy gives its kind.
        for signal in stated {
            #expect(try signal == DecisionSignal(signal.fact, points: signal.kind.points), "\(asked.label)")
        }
        return (
            stated.filter { !given.contains($0) }.map(\.fact),
            given.filter { !stated.contains($0) }.map(\.fact)
        )
    }

    /// The four ways, by their letters there: (a) the read, (b) the amount and (c) three signals left out, all of the
    /// hold's, and (d) the signals left out beside a pass. Nothing else differs, and the note has every signal the
    /// evaluator gives. In this day the evaluator gives at least one signal beside every pass.
    @Test func `the signals differ only in the four ways the architecture names`() throws {
        let day = try EvaluatedDay.standard()
        var passes = 0
        for asked in day.asked {
            let (ahead, unsaid) = try Self.differences(asked, in: day)
            switch asked.host {
            case SampleDayReview.held:
                #expect(ahead == [
                    .upload(1_200_000, .moreThanKnownUsual, .new), // (b)
                    .sensitiveRead(.awsCredentials, before: .seconds(12)), // (a)
                ])
                #expect(unsaid == [ // (c)
                    .autonomousActor(.agent), .newForActor(historyComplete: true), .notRecognized,
                ])
            case SampleDayReview.telemetry:
                #expect(ahead.isEmpty && unsaid.isEmpty)
            default:
                passes += 1
                #expect(ahead.isEmpty, "\(asked.label)")
                #expect(!unsaid.isEmpty, "\(asked.label)") // (d)
                if let kind = asked.key.actor.sessionKind {
                    #expect(unsaid.contains(.autonomousActor(kind)), "\(asked.label)")
                }
            }
        }
        #expect(passes == day.asked.count - 2)
    }

    /// The list there is the one above. When a ticket takes a departure away, its letter goes from both.
    @Test func `the architecture names those four ways and no other`() throws {
        let text = String(bytes: Bundled.bytes("docs/engineering/architecture.md"), encoding: .utf8) ?? ""
        let listed = try #require(
            text.components(separatedBy: "\n").first { $0.contains("the policy departs from the live product") }
        )
        #expect(listed.contains("in four things"))
        #expect(listed.matches(of: /\(([a-z])\)/).map { String($0.output.1) } == ["a", "b", "c", "d"])
    }

    /// The evaluator reads what was reached from the table and the timeline states it, and the two are one: a place is
    /// new for its actor, or for this Mac, exactly where the record calls the connection a first contact. Beside a pass
    /// that rests on something else a wrong history would show nowhere else. Another account's connection is left out:
    /// it is in no history, and its record calls it no first contact.
    @Test func `what is new to the evaluator is what the timeline calls a first contact`() throws {
        let day = try EvaluatedDay.standard()
        let records = try Activity.records(Activity.make().inputs(through: Day.now))
        let contacts = Dictionary(records.map { ($0.id, $0.firstContact) }, uniquingKeysWith: { first, _ in first })
        var new: [String?] = []
        for asked in day.asked where !asked.key.isOtherAccount {
            let signals = try day.evaluation(of: asked).signals
            let contact = try #require(contacts[asked.connection])
            #expect((signals.newForActor == .new) == (contact.forActor == .known(true)), "\(asked.label)")
            #expect((signals.newForMac == .new) == (contact.forMac == .known(true)), "\(asked.label)")
            if signals.newForActor == .new {
                new.append(asked.host)
            }
            // Only for the actors whose connections can be scored does the table keep a history.
            let isKept = asked.key.actor.sessionKind != nil || asked.key.actor == .system(strength: .observed)
            #expect((signals.newForActor == .notKnown) == !isKept, "\(asked.label)")
        }
        #expect(new == [SampleDayReview.telemetry, SampleDayReview.held])
    }

    // MARK: - The hold at 09:40:07

    /// Without the departures it is a hold all the same: at its start, with nothing sent and no read seen, the four
    /// signals the evaluator gives reach the hold's threshold and no further.
    @Test func `the hold at 09:40:07 is held as it starts, by four signals that just reach the threshold`() throws {
        let day = try EvaluatedDay.standard()
        let asked = try day.connection(to: SampleDayReview.held)
        #expect(asked.start == Day.at(9, 40, 7))
        let given = try day.evaluation(of: asked)
        #expect(given.decision.verdict == .hold)
        #expect(given.decision.reason == .scored)
        #expect(try DecisionSignal.signals(given.signals).map(\.fact) == [
            .autonomousActor(.agent), .newForActor(historyComplete: true), .newForMac(historyComplete: true),
            .notRecognized,
        ])
        let score = given.signals.kinds.reduce(0) { $0 + $1.points }
        #expect(score == Int(day.demo.admitted.policy.settings.holdFrom))

        // One signal fewer is a note: here, had another app been there before.
        var history = day.demo.history(before: asked.start)
        try history.onThisMac.insert(.name(#require(HostName(ObservedString(SampleDayReview.held)))))
        let known = try day.evaluation(
            of: asked.key, at: asked.start, sessions: day.review.sessions(at: asked.start), history: history
        )
        #expect(known.decision.verdict == .note)
        #expect(known.decision.reason == .scored)
    }

    /// (b) is only about when the amount is known. Asked about once it has the bytes the day says it tried to send,
    /// the evaluator gives the very upload the day states, and what the day then has alone is the read.
    @Test func `asked with the bytes the hold tried to send, the evaluator gives the upload the day states`() throws {
        let day = try EvaluatedDay.standard()
        let asked = try day.connection(to: SampleDayReview.held)
        let attempted = try #require(DemoHoldTests.prompt(day.review).amounts.largestAttempted)
        let given = try day.evaluation(of: asked, sent: attempted)
        #expect(given.decision.verdict == .hold)
        #expect(given.decision.reason == .scored)
        let (ahead, unsaid) = try Self.differences(asked, in: day, sent: attempted)
        #expect(ahead == [.sensitiveRead(.awsCredentials, before: .seconds(12))])
        #expect(unsaid == [.autonomousActor(.agent), .newForActor(historyComplete: true), .notRecognized])
    }

    /// The prompt and the two cards of the day are about the flows the evaluator was asked about, and no others.
    @Test func `the hold and the note in review are the flows the evaluator held and noted`() throws {
        let day = try EvaluatedDay.standard()
        let held = try day.connection(to: SampleDayReview.held)
        let noted = try day.connection(to: SampleDayReview.telemetry)
        #expect(try DemoHoldTests.prompt(day.review).first.key == held.key)
        let items = day.review.queue(through: Day.now).items.dropFirst()
        #expect(items.count == 2)
        for (item, asked) in zip(items, [noted, held]) {
            #expect(item.record.actor == asked.key.actor)
            #expect(item.record.place == .kept(asked.key.destination, rule: nil))
            #expect(try item.record.reason == day.evaluation(of: asked).decision.reason)
        }
        let others = try day.asked.filter { try day.evaluation(of: $0).decision.verdict != .pass }
        #expect(others.map(\.connection) == [noted.connection, held.connection])
    }

    // MARK: - Codex's stop of the day before

    /// The stop that waits in review, as the filter would have given it at 08:31 the day before: in the session that
    /// ran then, with what had been reached before the sample day.
    static func earlierStop(in day: EvaluatedDay) throws -> (item: ReviewItem, given: Evaluation) {
        let item = try #require(day.review.queue(through: day.scenario.dayStart).items.first)
        guard case let .session(session) = item.record.actor, case let .kept(destination, _) = item.record.place else {
            throw EvaluatedDayFailure.notASessionsFlow
        }
        let moment = Day.at(8, 31).addingTimeInterval(-86400)
        #expect(item.firstSeen == DemoReview.moment(moment).wall)
        let key = FlowKey(
            actor: .session(session),
            destination: destination,
            transport: .tcp,
            historyIsNotKept: false,
            isOtherAccount: false
        )
        return try (item, day.evaluation(
            of: key, at: moment, sessions: [session], history: day.demo.history(before: moment)
        ))
    }

    /// It is the scope's setting that stops it: the score alone, high as it is, never stops anything.
    @Test func `the stop of the day before is what Codex's scope does with something new`() throws {
        let day = try EvaluatedDay.standard()
        let (item, given) = try Self.earlierStop(in: day)
        let scope = try SampleDayReview.scope(of: "Codex", in: day.demo.admitted.policy)
        #expect(item.cause == .stopped)
        #expect(given.decision.verdict == .stop)
        #expect(given.decision.reason == item.record.reason)
        #expect(given.decision.reason == .onNewFloor)
        #expect(given.decision.onNew == .stop)
        #expect(given.decision.scope == scope.id)
        #expect(try DecisionSignal.signals(given.signals).map(\.fact) == [
            .autonomousActor(.agent), .newForActor(historyComplete: true), .newForMac(historyComplete: true),
            .bareAddress, .notRecognized,
        ])
        #expect(given.signals.kinds.reduce(0) { $0 + $1.points } == 8)

        // With the preset's own setting it would have been held, by its score.
        let scored = try EvaluatedDay { policy in
            let index = try #require(policy.scopes.firstIndex { $0.id == scope.id })
            policy.scopes[index].onNew = Preset.named(scope.preset).onNew
        }
        let without = try Self.earlierStop(in: scored).given.decision
        #expect(without.verdict == .hold)
        #expect(without.reason == .scored)
    }

    /// The other scopes' settings show in none of the day's decisions: nothing the bot reached was new. So each session
    /// is asked about the telemetry as it was first reached, a place new to all four that scores a note and no more.
    @Test func `something new gets what each scope's own setting does with it`() throws {
        let day = try EvaluatedDay.standard()
        let telemetry = try day.connection(to: SampleDayReview.telemetry)
        let expected: [(name: String, decided: (verdict: Verdict, reason: ReasonCode))] = [
            ("Claude Code", (.note, .scored)), ("Cursor", (.note, .scored)),
            ("Codex", (.stop, .onNewFloor)), ("OpenClaw", (.hold, .onNewFloor)),
        ]
        #expect(expected.count == day.demo.admitted.policy.scopes.count)
        for row in expected {
            let actor = try #require(Day.scenario.actors.first { $0.name.untrusted == row.name })
            let own = try #require(day.asked.first { $0.actor == actor.id && $0.key.actor.sessionKind != nil })
            var key = telemetry.key
            key.actor = own.key.actor
            let given = try day.evaluation(of: key, at: telemetry.start)
            #expect(given.decision.verdict == row.decided.verdict, "\(row.name)")
            #expect(given.decision.reason == row.decided.reason, "\(row.name)")
            #expect(given.decision.scope == day.demo.scope(of: actor.id)?.id, "\(row.name)")
            #expect(given.signals.newForActor == .new && given.signals.newForMac == .new, "\(row.name)")
        }
    }

    // MARK: - Another account's connection

    /// Sight only shows it (`../decisions.md` #62 a), and that is the reason whatever the mode: Watch, which passes
    /// everything for a reason of its own, and Lockdown, which stops what no scope allows, included. Asked as if the
    /// program were the person's, the evaluator never gives that reason.
    @Test(arguments: Mode.allCases)
    func `another account's connection passes for being another account's in every mode`(_ mode: Mode) throws {
        let day = try EvaluatedDay { $0.mode = mode }
        let others = day.asked.filter(\.key.isOtherAccount)
        let records = try Activity.otherAccountRecords(Activity.make().inputs(through: Day.now))
        #expect(Set(others.map(\.connection)) == Set(records.map(\.id)))
        #expect(others.count == 1)
        for asked in others {
            let decision = try day.evaluation(of: asked).decision
            #expect(decision.verdict == .pass)
            #expect(decision.reason == .otherAccount)
            #expect(try decision.reason == day.stated(asked).reason)
            #expect(decision.scope == nil && decision.onNew == nil && decision.outer == nil)
            #expect(decision.inGuard?.verdict == (mode == .watch ? .pass : nil))
            #expect(decision.inGuard?.reason == (mode == .watch ? .otherAccount : nil))

            var persons = asked.key
            persons.isOtherAccount = false
            #expect(try day.evaluation(of: persons, at: asked.start).decision.reason != .otherAccount)
        }
    }

    // MARK: - What the comparison does not cover

    /// Who made a connection is the day's word on both sides, so nothing here speaks of attribution. Of the three
    /// agents the registry lists, it has Cursor as an app that starts no session, and an app has no scope: Cursor's
    /// 52 connections would pass all the same, for having no scope and not for being in scope.
    @Test func `as the app the registry has it as, Cursor would pass for having no scope`() throws {
        let day = try EvaluatedDay.standard()
        let sample = Set(SampleDay.actorRows.compactMap(\.registryKey))
        let entries = try #require(Bundled.registry).entries.filter { sample.contains($0.key.rawValue) }
        #expect(entries.count == 3)
        #expect(entries.filter { !$0.isSessionRoot }.map(\.key.rawValue) == ["cursor"])

        let cursor = try #require(Day.scenario.actors.first { $0.name.untrusted == "Cursor" })
        let connections = day.asked.filter { $0.actor == cursor.id }
        #expect(connections.count == 52)
        for asked in connections {
            var app = asked.key
            app.actor = .app(signature: nil)
            let given = try day.evaluation(of: app, at: asked.start).decision
            #expect(try given.verdict == day.stated(asked).verdict, "\(asked.label)")
            #expect(given.reason == .noScope, "\(asked.label)")
        }
    }
}

/// Why a helper above could not give what a test asked of it.
enum EvaluatedDayFailure: Error {
    case notASessionsFlow
}
