// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the Agents list reads, at one moment: the day's connections, the sessions going on, the programs that may
/// be agents and what Sight could not read. One value, so that a page is never made from two moments.
///
/// It is what demo mode's sample day gives (`DemoAgents`) and what the live source gives once there is one. It is not
/// `Codable`.
public struct AgentsReading: Sendable {
    /// The day's connections, as the timeline's own inputs (`BurstGrouper.Input`), ending with the watermark.
    public let inputs: [BurstGrouper.Input]

    /// When the day the totals are of began: at midnight, or when the person last erased the activity if that was later
    /// (`CoveredTime.dayStart(midnight:erased:)`). A session first seen on an earlier day has been watched since then,
    /// so its totals of today can be whole.
    public let dayStart: Date

    /// Since when the source of the connections has told of every one of them and counted what each carries, or why it
    /// does not: `notCovered` for a source that looks at intervals, which counts no bytes. No session is called idle
    /// for a time before it, and none at all where it is not known (the lead's ruling on the feed's review).
    public let connectionsCountedSince: Observed<Date>

    /// What the day's sources can know of its connections, as a session's page has it (`AgentSessionReading`). It has
    /// no default: a source that leaves it out would have its day told by what the rows happen to hold.
    public let connections: AgentSessionReading.Connections

    /// The agents' and bots' sessions going on, each once. None that has ended (the lead's ruling Q17 on M2-12), and
    /// none of another account (`../decisions.md` #62 a).
    public let sessions: [OngoingSession]

    /// The programs that may be agents.
    public let possibleAgents: [PossibleAgentEvidence]

    /// Whether Sight can recognize a bot at all: with no bot in its list of agents the page says so and never draws an
    /// empty group (ruling Q23).
    public let recognizesBots: Bool

    /// What Sight could not read, which the page says. That no agent runs is not one of them: the page sees that
    /// itself.
    public let notices: Set<AgentsNotice>

    /// Makes a reading.
    public init(
        inputs: [BurstGrouper.Input],
        dayStart: Date,
        connectionsCountedSince: Observed<Date>,
        connections: AgentSessionReading.Connections,
        sessions: [OngoingSession],
        possibleAgents: [PossibleAgentEvidence] = [],
        recognizesBots: Bool,
        notices: Set<AgentsNotice> = []
    ) {
        self.inputs = inputs
        self.dayStart = dayStart
        self.connectionsCountedSince = connectionsCountedSince
        self.connections = connections
        self.sessions = sessions
        self.possibleAgents = possibleAgents
        self.recognizesBots = recognizesBots
        self.notices = notices
    }

    /// What a day of a session's ledger can know of its connections, which its page's reading says alike
    /// (`AgentSessionReading.knowledge(of:)`): the form of the places in its open row in Glance goes by it.
    public func knowledge(of day: LedgerDay) -> DayKnowledge {
        connections.knowledge(of: day)
    }
}

extension AgentsReading: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agents reading>"
}
