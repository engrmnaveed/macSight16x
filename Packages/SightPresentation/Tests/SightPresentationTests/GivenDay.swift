// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation

/// A day given whole, for a test that reads it with some of its inputs changed: a reading holds only what they add up
/// to (`AgentsReading.ledger`).
struct GivenDay {
    var inputs: [BurstGrouper.Input]
    var countedSince: Observed<Date>
    var connections: AgentSessionReading.Connections
    var treatedAsBrowsers: Set<SessionID> = []
    var hasUnreadable = false
    var possibleAgents: [PossibleAgentEvidence]

    /// The rest of what is read.
    private let rest: AgentsReading

    /// The inputs a reading was made of, with the reading.
    init(_ inputs: [BurstGrouper.Input], of reading: AgentsReading) {
        self.inputs = inputs
        countedSince = reading.connectionsCountedSince
        connections = reading.connections
        possibleAgents = reading.possibleAgents
        rest = reading
    }

    /// The sample day at a moment.
    @MainActor
    static func sample(at moment: Date = AgentsDay.now) throws -> GivenDay {
        let activity = try ActivityDemoTests.activity()
        let agents = try DemoAgents(scenario: ActivityDemoTests.scenario, activity: activity)
        return GivenDay(activity.inputs(through: moment), of: agents.reading(at: moment))
    }

    /// What the list and Glance read of it.
    var reading: AgentsReading {
        var ledger = ActorsLedger(dayStart: rest.dayStart)
        ledger.hasUnreadable = hasUnreadable
        ledger.apply(inputs, treatedAsBrowsers: treatedAsBrowsers)
        return AgentsReading(
            ledger: ledger,
            connectionsCountedSince: countedSince,
            connections: connections,
            closed: rest.closed,
            sessions: rest.goingOn,
            possibleAgents: possibleAgents,
            recognizesBots: rest.recognizesBots,
            notices: rest.notices
        )
    }

    /// The same day with some of it changed.
    func with(_ change: (inout GivenDay) throws -> Void) rethrows -> GivenDay {
        var day = self
        try change(&day)
        return day
    }

    /// The same day read as far as this alone.
    func read(through watermark: Watermark) -> GivenDay {
        with { day in
            day.inputs.removeAll { input in
                if case .watermark = input {
                    true
                } else {
                    false
                }
            }
            day.inputs.append(.watermark(watermark))
        }
    }
}
