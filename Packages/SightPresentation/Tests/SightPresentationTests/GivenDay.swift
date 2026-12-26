// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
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
    var closed: PastClosed?
    var goingOn: SessionsGoingOn
    var possibleAgents: [PossibleAgentEvidence]

    /// The rest of what is read.
    private let rest: AgentsReading

    /// The inputs a reading was made of, with the reading.
    init(_ inputs: [BurstGrouper.Input], of reading: AgentsReading) {
        self.inputs = inputs
        countedSince = reading.connectionsCountedSince
        connections = reading.connections
        closed = reading.closed
        goingOn = reading.goingOn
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
            closed: closed,
            sessions: goingOn,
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

    /// The same day with none of its past connections, and why.
    func closed(_ why: PastClosed) -> GivenDay {
        with { $0.closed = why }
    }

    /// The same day with less known of who runs. Its sessions stay, but for the last ones where a test leaves some out.
    func knowing(
        lessTheLast left: Int = 0,
        notStored: Int = 0,
        areAllRowsRead: Bool = true,
        inOtherAccounts: Int = 0,
        firstPassEnded: Bool = true
    ) -> GivenDay {
        with { day in
            day.goingOn = SessionsGoingOn(
                sessions: day.goingOn.sessions.map { Array($0.dropLast(left)) }, hasStopped: false,
                notStored: notStored, areAllRowsRead: areAllRowsRead, inOtherAccounts: inOtherAccounts,
                firstPassEnded: firstPassEnded, observedThrough: day.goingOn.observedThrough
            )
        }
    }

    /// The same day with who runs not known: before Sight has looked, or since it stopped seeing it.
    func knowingNobody(hasStopped: Bool = false) -> GivenDay {
        with { day in
            day.goingOn = SessionsGoingOn(
                sessions: .unknown(.notReported), hasStopped: hasStopped, notStored: 0, areAllRowsRead: true,
                inOtherAccounts: 0, firstPassEnded: false, observedThrough: .unknown(.notReported)
            )
        }
    }
}
