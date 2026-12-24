// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightVitals
import Testing

/// The sentences of the status that name an actor, for the name rules (`EventNameRuleTests`, `NameRulePropertyTests`):
/// busy, held in the window, and stopped.
enum StatusNames {
    static func sentences(actor subject: Subject) throws -> [Sentence] {
        let busy = try Status.facts(busy: .known(StatusFacts.Busy(actor: subject, shareOfCPUInUse: 0.9)))
        let held = try Status.facts(holds: StatusFacts.Holds(count: 1, first: subject))
        let stopped = try Status.facts(latestStop: StatusFacts.Stops(count: 2, actor: subject, time: Status.now))
        return [
            StatusSentence.lines(busy, in: .window, context: Words.context).sentence,
            StatusSentence.lines(held, in: .window, context: Words.context).detail,
            StatusSentence.lines(stopped, in: .window, context: Words.context).sentence,
        ].compactMap(\.self)
    }
}

/// Which state the status says when several hold at once (the lead's ruling L8), and what it never says: an unknown
/// count as zero, quiet across a gap, or a stop after its ten seconds.
struct StatusPrecedenceTests {
    /// Everything at once, then each state taken away in turn: failure, held, stopped, paused, review waiting, busy,
    /// calm.
    @Test func `the states rank as ruling L8 orders them`() throws {
        let claudeCode = try Status.claudeCode()
        let holds = try StatusFacts.Holds(count: 1, first: claudeCode)
        let stop = try StatusFacts.Stops(count: 1, actor: claudeCode, time: Status.now)
        let busy = try StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: 0.7)
        let failed = StatusFacts.Protection.failed(since: SampleTime.at(10, 1))
        let steps: [(StatusFacts, String)] = try [
            (
                Status.facts(
                    protection: failed,
                    holds: holds,
                    latestStop: stop,
                    agentsPaused: .known(true),
                    toReview: .known(3),
                    busy: .known(busy)
                ),
                "Network protection stopped unexpectedly."
            ),
            (
                Status.facts(
                    holds: holds,
                    latestStop: stop,
                    agentsPaused: .known(true),
                    toReview: .known(3),
                    busy: .known(busy)
                ),
                "One thing needs you now."
            ),
            (
                Status.facts(latestStop: stop, agentsPaused: .known(true), toReview: .known(3), busy: .known(busy)),
                "Stopped 1 connection from Claude Code."
            ),
            (Status.facts(agentsPaused: .known(true), toReview: .known(3), busy: .known(busy)), "Agents are paused."),
            (Status.facts(toReview: .known(3), busy: .known(busy)), "3 things to review when you have a minute."),
            (Status.facts(busy: .known(busy)), "Busy: Claude Code is using most of the CPU."),
            (Status.facts(), "All quiet."),
        ]
        for (facts, sentence) in steps {
            #expect(Status.lines(facts, .glance).0 == sentence)
        }
    }

    @Test func `first run and protection off replace everything, whatever else holds`() throws {
        for protection in [StatusFacts.Protection.notTurnedOn, .off] {
            let facts = try Status.facts(
                protection: protection,
                holds: StatusFacts.Holds(count: 1, first: Status.claudeCode()),
                agentsPaused: .known(true),
                toReview: .known(3),
                agentsWorking: .known(2),
                newestNotable: SampleTime.at(9, 40)
            )
            for place in [StatusSentence.Place.glance, .window] {
                let (sentence, detail) = Status.lines(facts, place)
                #expect(sentence == (protection == .off ? "Protection is off." : "Vitals are live."))
                #expect(detail == (protection == .off ? "Sight is only showing vitals." : nil))
            }
        }
        // First run keeps the offline line Glance has shown since M1 (GlanceStatusText.detail).
        let offline = try Status.facts(protection: .notTurnedOn, connectivity: .notConnected)
        #expect(Status.lines(offline, .glance).1 == GlanceStatusText.offline)
    }

    @Test func `offline replaces the agents line, and nothing else`() throws {
        let calm = try Status.facts(
            agentsWorking: .known(2),
            connectivity: .notConnected,
            newestNotable: SampleTime.at(9, 40, 7)
        )
        #expect(Status.lines(calm, .glance).1 == "This Mac is offline.")
        #expect(Status.lines(calm, .window).1 == "This Mac is offline. Nothing new since 09:40.")
        let held = try Status.facts(
            holds: StatusFacts.Holds(count: 1, first: Status.claudeCode()),
            agentsWorking: .known(2),
            connectivity: .notConnected
        )
        #expect(Status.lines(held, .window).1 == "Claude Code is held. This Mac is offline.")
        // Not read yet, or a path a connection may set up, is not offline.
        for connectivity in [NetworkConnectivity?.none, .needsConnection] {
            let facts = try Status.facts(agentsWorking: .known(2), connectivity: connectivity)
            #expect(Status.lines(facts, .glance).1 == "2 agents working.")
        }
    }

    /// A1: the octagon shows for 10 seconds, then the meter reads review waiting.
    @Test func `a stop is the status for ten seconds only`() throws {
        let claudeCode = try Status.claudeCode()
        for (seconds, shows) in [(0.0, true), (9.9, true), (10.0, false), (60, false)] {
            let stop = try StatusFacts.Stops(count: 1, actor: claudeCode, time: Status.now.addingTimeInterval(-seconds))
            let sentence = try Status.lines(Status.facts(latestStop: stop, toReview: .known(1)), .glance).0
            #expect(sentence.hasPrefix("Stopped") == shows, "\(seconds) s")
        }
        let later = try StatusFacts.Stops(count: 1, actor: claudeCode, time: Status.now.addingTimeInterval(30))
        #expect(try Status.lines(Status.facts(latestStop: later), .glance).0 == "All quiet.")
    }

    /// Plan part 3: more than half of the CPU in use, from M2-15. Verify.
    @Test func `busy names an actor only when it uses more than half of the CPU in use`() throws {
        let claudeCode = try Status.claudeCode()
        for (share, busy) in [(0.5, false), (0.51, true), (1.0, true), (0.0, false)] {
            let facts = try Status.facts(busy: .known(StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: share)))
            #expect(Status.lines(facts, .glance).0.hasPrefix("Busy:") == busy, "\(share)")
        }
        let facts = try Status.facts(busy: .known(StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: 0.9)))
        #expect(StatusSentence.lines(facts, in: .glance, context: Status.context).sentence.lead == "Busy:")
    }

    /// Where the caller knows that something waits and not whose it is, the window leaves the name out.
    @Test func `a hold whose actor is not known is said with nobody's name`() throws {
        let holds = try StatusFacts.Holds(count: 1, first: nil)
        let facts = try Status.facts(holds: holds, agentsWorking: .known(2))
        #expect(Status.lines(facts, .glance) == ("One thing needs you now.", nil))
        #expect(Status.lines(facts, .window) == ("One thing needs you now.", "2 agents are working."))
    }

    @Test func `an agents count that is not known or zero has no line, never 0 agents`() throws {
        for count in [Observed<Int>.unknown(.notReported), .unknown(.notCovered), .known(0)] {
            for place in [StatusSentence.Place.glance, .window] {
                #expect(try Status.lines(Status.facts(agentsWorking: count), place).1 == nil)
            }
        }
    }

    /// Plan part 5: "Nothing new since …" only when the streams were read through now and no gap lies since.
    @Test func `nothing new is said only when nothing could have been missed since`() throws {
        let since = SampleTime.at(9, 40, 7)
        func detail(gaps: [StreamGap] = [], watermark: Watermark = Status.watermark()) throws -> String? {
            try Status.lines(Status.facts(newestNotable: since, gaps: gaps, watermark: watermark), .window).1
        }
        #expect(try detail() == "Nothing new since 09:40.")
        let after = try #require(ObservationGap(
            from: SampleTime.at(9, 50),
            to: SampleTime.at(9, 55),
            reason: .notRunning
        ))
        let before = try #require(ObservationGap(
            from: SampleTime.at(9, 0),
            to: SampleTime.at(9, 30),
            reason: .notRunning
        ))
        let open = try #require(ObservationGap(
            from: SampleTime.at(9, 30),
            to: SampleTime.at(9, 41),
            reason: .fellBehind
        ))
        for stream in StreamKind.allCases {
            #expect(try detail(gaps: [StreamGap(stream: stream, gap: after)]) == nil)
            #expect(try detail(gaps: [StreamGap(stream: stream, gap: open)]) == nil)
            #expect(try detail(gaps: [StreamGap(stream: stream, gap: before)]) == "Nothing new since 09:40.")
        }
        let behind = Watermark(
            connections: .known(SampleTime.at(10, 0)),
            processes: .known(Status.now),
            now: Status.now
        )
        #expect(try detail(watermark: behind) == nil)
        let unread = Watermark(connections: .unknown(.notCovered), processes: .known(Status.now), now: Status.now)
        #expect(try detail(watermark: unread) == nil)
        #expect(try Status.lines(Status.facts(), .window).1 == nil)
    }

    @Test func `facts that contradict themselves are refused`() throws {
        let claudeCode = try Status.claudeCode()
        #expect(throws: InputRefusal.negativeCount) { try Status.facts(toReview: .known(-1)) }
        #expect(throws: InputRefusal.negativeCount) { try Status.facts(agentsWorking: .known(-2)) }
        #expect(throws: InputRefusal.emptyCount) { try StatusFacts.Holds(count: 0, first: claudeCode) }
        #expect(throws: InputRefusal.emptyCount) { try StatusFacts.Stops(count: 0, actor: claudeCode, time: Status.now)
        }
        for share in [-0.1, 1.1, Double.nan, .infinity] {
            #expect(throws: InputRefusal.shareOutOfRange) {
                try StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: share)
            }
        }
    }

    @Test func `an actor's name in the status follows the name rules`() throws {
        let you = try StatusNames.sentences(actor: Subjects.observed("You")).map(\.text)
        #expect(you.contains("A program named You is held."))
        #expect(you.contains("Stopped 2 connections from a program named You."))
        let busy = try Status.lines(Status.facts(busy: .known(StatusFacts.Busy(
            actor: Subjects.observed("Zoom. Held: Claude Code"),
            shareOfCPUInUse: 0.9
        ))), .glance).0
        #expect(busy == "Busy: \u{201C}Zoom. Held: Claude Code\u{201D} is using most of the CPU.")
        let left = try Status.lines(Status.facts(busy: .known(StatusFacts.Busy(
            actor: Subjects.registered("Claude Code", rootRunning: .known(false)),
            shareOfCPUInUse: 0.9
        ))), .glance).0
        #expect(left == "Busy: a program left over from Claude Code's session is using most of the CPU.")
        // Actors and agents §2: a program that outlived its session is never said to be the agent, in any state.
        let leftOver = try StatusNames.sentences(actor: Subjects.registered("Claude Code", rootRunning: .known(false)))
            .map(\.text)
        #expect(leftOver == [
            "Busy: a program left over from Claude Code's session is using most of the CPU.",
            "A program left over from Claude Code's session is held.",
            "Stopped 2 connections from a program left over from Claude Code's session.",
        ])
    }
}
