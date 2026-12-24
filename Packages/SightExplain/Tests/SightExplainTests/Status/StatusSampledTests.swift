// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightVitals
import Testing

/// The status on a day on which connections are only looked at now and then, as on every day with no system extension
/// (the lead's ruling on a sampled day's header, M2-14): the vitals are live, so many agents run, and nothing more.
struct StatusSampledTests {
    static func facts(
        running: Observed<Int>,
        busy: Observed<StatusFacts.Busy?> = .unknown(.notCovered),
        connectivity: NetworkConnectivity? = .connected
    ) throws -> StatusFacts {
        try Status.facts(
            protection: .sampled(agentsRunning: running), busy: busy, connectivity: connectivity
        )
    }

    /// "At least" is never said: the count is of the processes that run, every one of which a look sees.
    @Test func `it says that the vitals are live and how many agents are running`() throws {
        let live = "Vitals are live."
        for (count, glance, window) in [
            (2, "2 agents running.", "2 agents are running."), (1, "1 agent running.", "1 agent is running."),
            (1450, "1,450 agents running.", "1,450 agents are running."),
        ] {
            let facts = try Self.facts(running: .known(count))
            #expect(Status.lines(facts, .glance) == (live, glance))
            #expect(Status.lines(facts, .window) == (live, window))
        }
    }

    @Test func `with none running, or a count that is not known, the sentence stands alone`() throws {
        for count in [Observed<Int>.known(0), .unknown(.notReported), .unknown(.notCovered)] {
            for place in StatusSentence.Place.allCases {
                #expect(try Status.lines(Self.facts(running: count), place) == ("Vitals are live.", nil))
            }
        }
    }

    @Test func `offline takes the place of the agents`() throws {
        for count in [Observed<Int>.known(2), .unknown(.notReported)] {
            let facts = try Self.facts(running: count, connectivity: .notConnected)
            for place in StatusSentence.Place.allCases {
                #expect(Status.lines(facts, place) == ("Vitals are live.", "This Mac is offline."))
            }
        }
    }

    /// The branch waits for M2-15, which tells who keeps the Mac busy. Before it nothing gives that fact, and no other
    /// one leads there: not one that is not known, not a Mac with no high load, and not an actor with half or less.
    @Test func `busy is said only of an actor known to use more than half of the CPU`() throws {
        let claudeCode = try Status.claudeCode()
        func busy(_ share: Double) throws -> StatusFacts.Busy {
            try StatusFacts.Busy(actor: claudeCode, shareOfCPUInUse: share)
        }
        for fact in try [
            Observed<StatusFacts.Busy?>.unknown(.notCovered), .unknown(.notReported), .known(nil), .known(busy(0.5)),
        ] {
            #expect(try Status.lines(Self.facts(running: .known(2), busy: fact), .glance).0 == "Vitals are live.")
        }
        let facts = try Self.facts(running: .known(2), busy: .known(busy(0.51)))
        #expect(Status.lines(facts, .glance)
            == ("Busy: Claude Code is using most of the CPU.", "2 agents running."))
    }

    /// Whatever else is given, right or wrong, nothing leads from a day of looks to the words of a day on which Sight
    /// sees everything, or could hold or stop something.
    @Test func `no other fact changes a word of it`() throws {
        let claudeCode = try Status.claudeCode()
        let gap = try StreamGap(
            stream: .connections, gap: StatusUnknownTests.gap(from: SampleTime.at(10, 0), to: SampleTime.at(10, 5))
        )
        let unread = Watermark(connections: .unknown(.notCovered), processes: .known(Status.now), now: Status.now)
        let holds = try [nil, StatusFacts.Holds(count: 2, first: claudeCode)]
        let stops = try [nil, StatusFacts.Stops(count: 1, actor: claudeCode, time: Status.now)]
        for hold in holds {
            for stop in stops {
                for paused in [Observed<Bool>.known(false), .known(true), .unknown(.notReported)] {
                    for review in [Observed<Int>.known(0), .known(3), .unknown(.notReported)] {
                        for (gaps, watermark) in [([], Status.watermark()), ([gap], unread)] {
                            let facts = try Status.facts(
                                protection: .sampled(agentsRunning: .known(2)), holds: hold, latestStop: stop,
                                agentsPaused: paused, toReview: review, agentsWorking: .known(5),
                                newestNotable: SampleTime.at(9, 40), gaps: gaps, watermark: watermark
                            )
                            #expect(Status.lines(facts, .glance) == ("Vitals are live.", "2 agents running."))
                            #expect(Status.lines(facts, .window) == ("Vitals are live.", "2 agents are running."))
                        }
                    }
                }
            }
        }
    }

    @Test func `a count below zero is refused`() {
        #expect(throws: InputRefusal.negativeCount) { try Self.facts(running: .known(-1)) }
    }
}
