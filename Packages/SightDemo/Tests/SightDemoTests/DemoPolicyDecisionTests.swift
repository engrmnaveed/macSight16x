// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the sample day's policy decided about each connection (`DemoPolicy.decision(of:through:)`): stated as data,
/// since demo mode runs no evaluator, and checked against the timeline's records, the scopes and the copy guide.
struct DemoPolicyDecisionTests {
    // MARK: - Every connection has one

    /// The scenario's connections and another account's program's: each has a decision from the moment it is seen, and
    /// none before. What the timeline's record says became of it is the decision, but for a held connection that ended:
    /// the policy held it, and the record says it was stopped, as the person's answer left it.
    @Test func `every connection has a decision, and it agrees with the timeline's record`() throws {
        let activity = try Activity.make()
        let demo = try SampleDayPolicy.make(activity)
        var seen: Set<ConnectionID> = []
        for record in Activity.everyRecord(activity.inputs(through: Day.now)) {
            seen.insert(record.id)
            let moment = record.end?.time ?? record.lastSeen
            let decision = try #require(demo.decision(of: record.id, through: moment))
            #expect(decision.reason == record.reason)
            #expect(decision.actor == record.subject.kind)
            #expect(decision.hold?.outcome == record.hold?.outcome)
            #expect(decision.verdict == (record.hold == nil ? record.verdict : .hold))
            #expect(demo.decision(of: record.id, through: record.firstSeen.addingTimeInterval(-1)) == nil)
        }
        #expect(seen.isSuperset(of: Day.scenario.connections.map(\.id)))
        #expect(seen.count == Day.scenario.connections.count + 1)
    }

    /// No scope is asked about it, and nothing is said to have been noticed (`../decisions.md` #62 a).
    @Test func `another account's connection passes for being another account's`() throws {
        let activity = try Activity.make()
        let demo = try SampleDayPolicy.make(activity)
        let others = Activity.otherAccountRecords(activity.inputs(through: Day.now))
        #expect(!others.isEmpty)
        for record in others {
            let decision = try #require(demo.decision(of: record.id, through: Day.now))
            #expect(decision.verdict == .pass && decision.reason == .otherAccount)
            #expect(decision.signals.isEmpty && decision.onNew == nil && decision.hold == nil)
        }
    }

    @Test func `a connection that is not in the sample day has no decision`() throws {
        #expect(try SampleDayPolicy.make().decision(of: ConnectionID(rawValue: UUID()), through: Day.now) == nil)
    }

    /// One note, one hold, and a pass for every other connection: the day as the guide has it.
    @Test func `the day has one note and one hold, and no stop`() throws {
        let demo = try SampleDayPolicy.make()
        let decisions = Day.scenario.connections.compactMap { demo.decision(of: $0.id, through: Day.now) }
        #expect(decisions.count { $0.verdict == .note } == 1)
        #expect(decisions.count { $0.verdict == .hold } == 1)
        #expect(!decisions.contains { $0.verdict == .stop })
    }

    // MARK: - Each decision is what the scopes say

    /// Read by the policy's own matching: a connection that passed as in scope is covered by a May reach entry of its
    /// actor's scope, and one that was scored by none of its lists. An actor with no scope passed for having none.
    @Test func `a pass in scope is in the actor's scope, and what was scored is not`() throws {
        let activity = try Activity.make()
        let demo = try SampleDayPolicy.make(activity)
        let expansion = DemoExpansion(knowledgeBase: activity.knowledgeBase)
        var scored: [String] = []
        for connection in Day.scenario.connections {
            let decision = try #require(demo.decision(of: connection.id, through: Day.now))
            let actor = try #require(connection.process.knownValue.flatMap(Day.scenario.actor))
            let session = try SampleDayPolicy.session(of: actor, in: activity)
            guard let scope = session.flatMap({ demo.scope(of: $0) }) else {
                #expect(decision.reason == .noScope)
                #expect(decision.verdict == .pass)
                continue
            }
            let flow = FlowDestination(
                names: connection.hostName.knownValue.map { [$0] } ?? [],
                remote: connection.remote,
                direction: connection.direction
            )
            #expect(scope.use(.never, for: flow, expansion: expansion) == nil)
            #expect(scope.use(.alwaysAsk, for: flow, expansion: expansion) == nil)
            let mayReach = scope.use(.mayReach, for: flow, expansion: expansion)
            switch decision.reason {
            case .inScope: #expect(mayReach == .decides)
            case .scored:
                #expect(mayReach == nil)
                #expect(decision.onNew == .scored)
                scored.append(connection.hostName.knownValue?.name.untrusted ?? "")
            default: Issue.record("a connection of \(actor.name.untrusted) has another reason")
            }
        }
        #expect(scored == ["telemetry.toolchain.example", "files.drop.example"])
    }

    /// Codex's scope stops anything outside it, and nothing it did in the sample day was outside it.
    @Test func `the scope that stops something new stopped nothing today`() throws {
        let demo = try SampleDayPolicy.make()
        let codex = try #require(Day.scenario.actors.first { $0.name.untrusted == "Codex" })
        #expect(try SampleDayPolicy.scope(of: codex, in: demo)?.onNew == .stop)
        let mine = Day.scenario.connections.filter { $0.process.knownValue.map(codex.processes.contains) == true }
        #expect(mine.count == 9)
        for connection in mine {
            #expect(demo.decision(of: connection.id, through: Day.now)?.reason == .inScope)
        }
    }

    /// The possible agent, the apps and macOS have no scope, so nothing was asked of the score, and nothing noticed is
    /// said beside a pass that rests on something else.
    @Test func `a decision the score did not make states no signal and no setting`() throws {
        let demo = try SampleDayPolicy.make()
        for connection in Day.scenario.connections {
            let decision = try #require(demo.decision(of: connection.id, through: Day.now))
            #expect(decision.outer == nil)
            #expect(decision.history == .whole)
            guard decision.reason != .scored else { continue }
            #expect(decision.signals.isEmpty)
            #expect(decision.onNew == nil)
            #expect(decision.hold == nil)
        }
    }

    /// OpenClaw's 03:10 check reads as the sampling provider sees it, which can hold and stop nothing; every other
    /// connection has demo mode's own provider, which stands for one that can.
    @Test func `only the sampled connections could not have been held or stopped`() throws {
        let activity = try Activity.make()
        let demo = try SampleDayPolicy.make(activity)
        for record in Activity.everyRecord(activity.inputs(through: Day.now)) {
            let isSampled = record.coverage == ProviderCapabilities.sampling.coverage
            #expect(demo.decision(of: record.id, through: Day.now)?.canEnforce == .known(!isSampled))
        }
    }

    /// Where a browser connected is not kept (`../decisions.md` #98). Its decisions are all one value, so nothing in
    /// them can say that two of its connections went to different places.
    @Test func `a browser's decisions say nothing of where it connected`() throws {
        let demo = try SampleDayPolicy.make()
        let safari = try #require(Day.scenario.actors.first { $0.name.untrusted == "Safari" })
        let decisions = Day.scenario.connections
            .filter { $0.process.knownValue.map(safari.processes.contains) == true }
            .compactMap { demo.decision(of: $0.id, through: Day.now) }
        #expect(decisions.count == 8)
        let first = try #require(decisions.first)
        #expect(decisions.allSatisfy { $0 == first })
        #expect(first.verdict == .pass)
        #expect(first.reason == .noScope)
    }

    // MARK: - The two the score decided

    /// 09:26: an agent made it, and the telemetry is new for it and for this Mac: 5 points, a Note. The reason is the
    /// score's. Its scope has no "anywhere" for something new to be in.
    @Test func `the telemetry was noted by its score, as new for the agent and for this Mac`() throws {
        let detail = try Self.detail(to: "telemetry.toolchain.example")
        #expect(detail.verdict.text == "Noted")
        #expect(detail.reason?.text == "What Sight noticed about it decided this.")
        #expect(detail.signals.map(\.sentence.text) == [
            "New for this agent",
            "New: no app on this Mac other than a browser has contacted it before",
            "An agent made it",
        ])
        #expect(detail.signals.map(\.strengthWord) == ["Medium", "Light", nil])
        for scope in try SampleDayPolicy.make().admitted.policy.scopes {
            #expect(!scope.mayReach.contains { $0.target == .anywhere })
        }
    }

    /// The guide's three signals of the hold (§8), in its order and with its strengths, and that the place is new for
    /// the agent, which is stronger than the guide's third and so stands before it. An evaluator would also notice that
    /// an agent made it and that the place is not recognized (architecture §15.1 (c)).
    @Test func `the hold's signals are the guide's three, and that the place is new for the agent`() throws {
        let detail = try Self.detail(to: "files.drop.example")
        let guide = try Self.guideSignals()
        try #require(guide.count == 3)
        #expect(detail.signals.map(\.sentence.text)
            == [guide[0].words, guide[1].words, "New for this agent", guide[2].words])
        #expect(detail.signals.map(\.strengthWord)
            == [guide[0].strength, guide[1].strength, "Medium", guide[2].strength])
    }

    /// It waits from 09:40:07, and from 09:40:31 it is what the person answered, 24 seconds later.
    @Test func `the hold waits, and then says who ended it and after how long`() throws {
        let words = try [Day.at(9, 40, 7), Day.at(9, 40, 30), Day.at(9, 40, 31), Day.now].map { moment in
            try Self.detail(to: "files.drop.example", through: moment).verdict.text
        }
        let ended = "Stopped by you at 09:40:31, after Sight held it for 24 seconds"
        #expect(words == ["Held, waiting for you", "Held, waiting for you", ended, ended])
    }

    /// The two things of the sample hold the live product cannot give yet (architecture §15.1, `../decisions.md` #67),
    /// each until its ticket: that a credentials file was read just before (M5), and the amount, which is not known
    /// when a connection is held at its start (M3-17). No other decision of the day has either. When a ticket lands,
    /// its line goes from the list there and from this test.
    @Test func `only the hold states what the live product cannot give yet, the read and the amount`() throws {
        let demo = try SampleDayPolicy.make()
        let ahead: Set<DecisionSignal.Kind> = [.sensitiveRead, .largeUpload]
        for connection in Day.scenario.connections {
            let decision = try #require(demo.decision(of: connection.id, through: Day.now))
            let isTheHold = connection.hostName.knownValue?.name.untrusted == "files.drop.example"
            let found = Set(decision.signals.map(\.kind)).intersection(ahead)
            #expect(found == (isTheHold ? ahead : []))
        }
        let architecture = String(bytes: Bundled.bytes("docs/engineering/architecture.md"), encoding: .utf8) ?? ""
        let listed = try #require(
            architecture.components(separatedBy: "\n")
                .first { $0.contains("the policy departs from the live product") },
            "architecture §15.1 does not list where the sample policy departs"
        )
        #expect(listed.contains("M5"))
        #expect(listed.contains("M3-17"))
    }

    // MARK: - Helpers

    /// The detail of the decision about the connection to a host that only one connection of the day went to, in the
    /// guide's words.
    static func detail(to host: String, through moment: Date = Day.now) throws -> DecisionDetail {
        let reached = Day.scenario.connections.filter { $0.hostName.knownValue?.name.untrusted == host }
        try #require(reached.count == 1)
        let demo = try SampleDayPolicy.make()
        let decision = try #require(demo.decision(of: reached[0].id, through: moment))
        return DecisionDetail(decision, context: Activity.context)
    }

    /// The three signals of the hold as §8 lists them: the words in quotation marks, and the strength after the dash.
    static func guideSignals() throws -> [(words: String, strength: String)] {
        let lines = try String(contentsOf: CopyGuide.url, encoding: .utf8).components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("- Signals, strongest first, with their strength:") })
        return try lines[(start + 1)...].prefix { $0.hasPrefix("  ") }.map { line in
            let match = try #require(line.firstMatch(of: /^\s+\d\.\s+"(.+)"\s+—\s+(Strong|Medium|Light)$/))
            return (String(match.output.1), String(match.output.2))
        }
    }
}
