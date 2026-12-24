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
    ///
    /// **Of a session Sight treats as a browser they hold no place** (`isTreatedAsBrowser(_:)`), whatever was given, as
    /// in the reading of its page (`AgentSessionReading.inputs`): that none is kept is a promise (`../decisions.md`
    /// #98), and the source may still have some, until it has cleared the session. So no row of the list, and no line
    /// or place of Glance, can name one.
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

    /// The sessions of the day that Sight treats as a browser's, whether they go on or have ended.
    private let browsers: Set<BurstKey.Subject>

    /// The programs that may be agents.
    public let possibleAgents: [PossibleAgentEvidence]

    /// Whether Sight can recognize a bot at all: with no bot in its list of agents the page says so and never draws an
    /// empty group (ruling Q23).
    public let recognizesBots: Bool

    /// What Sight could not read, which the page says. That no agent runs is not one of them: the page sees that
    /// itself.
    public let notices: Set<AgentsNotice>

    /// Makes a reading.
    ///
    /// `treatedAsBrowsers` are the agents and bots, each with its session, whose program Sight treats as a browser
    /// (`UnkeptPlaces.treatedAsBrowser`): every such session with a connection in the day, also one that has ended. It
    /// has no default: a source that leaves it out would have the list name places that Sight says it does not keep.
    public init(
        inputs: [BurstGrouper.Input],
        dayStart: Date,
        connectionsCountedSince: Observed<Date>,
        connections: AgentSessionReading.Connections,
        sessions: [OngoingSession],
        treatedAsBrowsers: [Subject],
        possibleAgents: [PossibleAgentEvidence] = [],
        recognizesBots: Bool,
        notices: Set<AgentsNotice> = []
    ) {
        let browsers = Set(treatedAsBrowsers.map { BurstKey.Subject($0) })
        self.inputs = inputs.map { input in
            guard case let .connection(record) = input, browsers.contains(BurstKey.Subject(record.subject)) else {
                return input
            }
            return input.placeNotKept
        }
        self.browsers = browsers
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

    /// Whether Sight treats the program of an agent's or a bot's session as a browser, so that no place of the session
    /// is kept.
    public func isTreatedAsBrowser(_ subject: Subject) -> Bool {
        browsers.contains(BurstKey.Subject(subject))
    }
}

extension AgentsReading: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agents reading>"
}
