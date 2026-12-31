// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the Agents list reads, at one moment: the day's connections, the sessions going on, the programs that may
/// be agents and what Sight could not read. One value, so that a page is never made from two moments.
///
/// It is what demo mode's sample day gives (`DemoAgents`) and what the live source gives once there is one. It is not
/// `Codable`.
public struct AgentsReading: Sendable {
    /// A stored reply belongs to the day its reader began in.
    public internal(set) var edition: BrowserSessions.Edition?

    /// The day's connections, added up by who made them. A source that keeps the day from read to read gives the ledger
    /// it keeps, so that a read costs what the day's actors and its open connections do.
    ///
    /// **Of a session Sight treats as a browser it holds no place** (`isTreatedAsBrowser(_:)`), whatever was given, as
    /// in the reading of its page (`AgentSessionReading.inputs`). So no row of the list, and no line or place of
    /// Glance, can name one.
    public let ledger: ActorsLedger

    /// Since when the source of the connections has told of every one of them and counted what each carries, or why it
    /// does not: `notCovered` for a source that looks at intervals, which counts no bytes. No session is called idle
    /// for a time before it, and none at all where it is not known (the lead's ruling on the feed's review).
    public let connectionsCountedSince: Observed<Date>

    /// What the day's sources can know of its connections, as a session's page has it (`AgentSessionReading`). It has
    /// no default: a source that leaves it out would have its day told by what the rows happen to hold.
    public let connections: AgentSessionReading.Connections

    /// Why the day came without its past connections, or `nil` when it has them. Who runs is known all the same, and
    /// nothing is said of what any of them was connected to: `ledger` then has no connection, whatever was given.
    public let closed: PastClosed?

    /// What is known of the sessions going on. It has no default: a source that could not see one, or not every one,
    /// would otherwise be read as one that found none.
    public let goingOn: SessionsGoingOn

    /// The agents' and bots' sessions going on that can be listed, each once. None that has ended (the lead's ruling
    /// Q17 on M2-12), and none of another account (`../decisions.md` #62 a). That there is none here does not say that
    /// none runs (`goingOn`).
    public var sessions: [OngoingSession] {
        guard case let .known(sessions) = goingOn.sessions else { return [] }
        return sessions
    }

    /// The programs that may be agents.
    public let possibleAgents: [PossibleAgentEvidence]

    /// Whether Sight can recognize a bot at all: with no bot in its list of agents the page says so and never draws an
    /// empty group (ruling Q23).
    public let recognizesBots: Bool

    /// What Sight could not read, which the page says. Why an agent that runs may not be listed is not among them, nor
    /// that there is none: `notices(_:)` adds what `goingOn` says of that.
    public let notices: Set<AgentsNotice>

    /// When the day the totals are of began: at midnight, or when the person last erased the activity if that was later
    /// (`CoveredTime.dayStart(midnight:erased:)`). A session first seen on an earlier day has been watched since then,
    /// so its totals of today can be whole.
    public var dayStart: Date {
        ledger.dayStart
    }

    /// Makes a reading of a day that is kept.
    public init(
        ledger: ActorsLedger,
        connectionsCountedSince: Observed<Date>,
        connections: AgentSessionReading.Connections,
        closed: PastClosed?,
        sessions: SessionsGoingOn,
        possibleAgents: [PossibleAgentEvidence] = [],
        recognizesBots: Bool,
        notices: Set<AgentsNotice> = []
    ) {
        self.ledger = closed == nil ? ledger : ledger.withoutConnections
        self.connectionsCountedSince = connectionsCountedSince
        self.connections = connections
        self.closed = closed
        goingOn = sessions
        self.possibleAgents = possibleAgents
        self.recognizesBots = recognizesBots
        self.notices = notices
    }

    /// Makes a reading of a day given whole, as the timeline's own inputs (`BurstGrouper.Input`), in any order but for
    /// its watermarks. `treatedAsBrowsers` are the ledger's (`ActorsLedger.init(dayStart:treatedAsBrowsers:)`).
    public init(
        inputs: [BurstGrouper.Input],
        dayStart: Date,
        connectionsCountedSince: Observed<Date>,
        connections: AgentSessionReading.Connections,
        closed: PastClosed? = nil,
        sessions: SessionsGoingOn,
        treatedAsBrowsers: Set<SessionID>,
        possibleAgents: [PossibleAgentEvidence] = [],
        recognizesBots: Bool,
        notices: Set<AgentsNotice> = []
    ) {
        var ledger = ActorsLedger(dayStart: dayStart, treatedAsBrowsers: treatedAsBrowsers)
        ledger.apply(inputs)
        self.init(
            ledger: ledger,
            connectionsCountedSince: connectionsCountedSince,
            connections: connections,
            closed: closed,
            sessions: sessions,
            possibleAgents: possibleAgents,
            recognizesBots: recognizesBots,
            notices: notices
        )
    }

    /// All that has to be said of what is listed (`AgentsNotice.shown(_:listsRows:)`): what Sight could not read, and
    /// why an agent that runs may not be there, or that none runs.
    public func notices(_ formatter: SightFormatter) -> Set<AgentsNotice> {
        notices.union(AgentsNotice.all(of: goingOn, formatter: formatter))
    }

    /// What a day of a session's ledger can know of its connections, which its page's reading says alike
    /// (`AgentSessionReading.knowledge(of:)`): the form of the places in its open row in Glance goes by it.
    public func knowledge(of day: LedgerDay) -> DayKnowledge {
        connections.knowledge(of: day)
    }

    public var runsOnly: AgentsReading {
        AgentsReading(
            ledger: ledger.withoutConnections, connectionsCountedSince: connectionsCountedSince,
            connections: .notWatched, closed: closed, sessions: goingOn, recognizesBots: recognizesBots
        )
    }

    /// Whether Sight treats the program of an agent's or a bot's session as a browser, so that no place of the session
    /// is kept.
    public func isTreatedAsBrowser(_ subject: Subject) -> Bool {
        ledger.isTreatedAsBrowser(subject)
    }
}

extension AgentsReading: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agents reading>"
}
