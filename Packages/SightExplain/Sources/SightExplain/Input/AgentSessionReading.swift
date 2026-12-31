// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Everything the page of one session going on reads, at one moment (B7; docs/engineering/views.md §14.11). One value,
/// so that a page is never made from two moments.
///
/// It is the Agents list's reading (`AgentsReading`) for one session, with what the page shows and the list does not:
/// when each command began, which sensitive files were read, and why no place is kept where none is. None of these has
/// a default, nor has what the source could not read: a source that leaves one out would otherwise be read as one that
/// saw nothing. It is not `Codable`.
public struct AgentSessionReading: Sendable {
    /// A stored reply belongs to the day its reader began in.
    public internal(set) var edition: BrowserSessions.Edition?

    /// What the day's sources can know of its connections, whether or not the session made any: a session with none
    /// has no connection to say it.
    public enum Connections: Sendable, Equatable {
        /// How surely the sources learn each fact, the best any source of the day does, and whether one of them decides
        /// on connections (`ProviderCapabilities.canEnforce`).
        case seen(ConnectionCoverage, areDecided: Bool)
        /// Connections are not watched.
        case notWatched

        /// How the sources learn that a connection was made, or `nil` where connections are not watched.
        public var existence: Coverage? {
            guard case let .seen(coverage, _) = self else { return nil }
            return coverage.existence
        }

        /// Whether one of the sources can name where a connection went.
        var canName: Bool {
            guard case let .seen(coverage, _) = self else { return false }
            return coverage.hostName != .unavailable
        }

        /// What a day of a ledger can know of its connections, where these are its sources.
        func knowledge(of day: LedgerDay) -> DayKnowledge {
            switch self {
            case let .seen(coverage, areDecided): DayKnowledge(day, sources: coverage, decide: areDecided)
            case .notWatched: DayKnowledge(day, sources: nil, decide: false)
            }
        }
    }

    /// What the source knows of the commands the session ran.
    public enum Commands: Sendable, Equatable {
        /// When each began, in any order, and how surely the source tells of every one.
        case began([Date], coverage: Coverage)
        /// Commands are not watched.
        case notWatched
    }

    /// What the source knows of the sensitive files the session read.
    public enum Files: Sendable, Equatable {
        /// Each read, in any order, and how surely the source tells of every one.
        case read([SensitiveRead], coverage: Coverage)
        /// Files are not watched.
        case notWatched
    }

    /// The day's connections, as the timeline's own inputs, ending with the watermark: the whole day's, as the list has
    /// them, or the session's alone with every gap, look and watermark.
    ///
    /// **Of a session Sight treats as a browser they hold no place** (`unkeptPlaces`), whatever was given: that none is
    /// kept is a promise (`../decisions.md` #98), and the source may still have some, until it has cleared the session.
    /// So no row, line or mark of its page can name one.
    public let inputs: [BurstGrouper.Input]

    /// When the day the totals are of began (`AgentsReading.dayStart`).
    public let dayStart: Date

    /// Whether some of what is stored of the day could not be read (`ActorsLedger.hasUnreadable`). Nothing says whose
    /// it was, so every total of the page is then the least there may have been.
    public let hasUnreadable: Bool

    /// Since when the source has told of every connection and counted what each carries, or why it does not
    /// (`AgentsReading.connectionsCountedSince`).
    public let connectionsCountedSince: Observed<Date>

    /// What the day's sources can know of its connections.
    public let connections: Connections

    /// Why the day came without its past connections, or `nil` when it has them (`AgentsReading.closed`). The page then
    /// says that, and nothing of any connection: `inputs` have none and `connections` are not watched, whatever was
    /// given.
    public let closed: PastClosed?

    /// The session.
    public let session: OngoingSession

    /// The commands it ran.
    public let commands: Commands

    /// The sensitive files it read.
    public let files: Files

    /// Why no place of the session is kept. That Sight treats it as a browser goes for each of its places (`inputs`);
    /// the other two are read only where none is kept.
    public let unkeptPlaces: UnkeptPlaces

    /// Makes a reading.
    public init(
        inputs: [BurstGrouper.Input],
        dayStart: Date,
        hasUnreadable: Bool,
        connectionsCountedSince: Observed<Date>,
        connections: Connections,
        closed: PastClosed?,
        session: OngoingSession,
        commands: Commands,
        files: Files,
        unkeptPlaces: UnkeptPlaces
    ) {
        let inputs = closed == nil ? inputs : inputs.filter { input in
            if case .connection = input {
                false
            } else {
                true
            }
        }
        self.inputs = switch unkeptPlaces {
        case .treatedAsBrowser: inputs.map(\.placeNotKept)
        case .notToldInTime, .noReasonNow: inputs
        }
        self.dayStart = dayStart
        self.hasUnreadable = hasUnreadable
        self.connectionsCountedSince = connectionsCountedSince
        self.connections = closed == nil ? connections : .notWatched
        self.closed = closed
        self.session = session
        self.commands = commands
        self.files = files
        self.unkeptPlaces = unkeptPlaces
    }

    /// The session's own ledger as of a moment, which every figure, row and slice of the page is made from.
    public func day(at moment: Date) -> LedgerDay {
        let life = LedgerScope.Life(start: session.start)
        var ledger = DestinationLedger(start: dayStart, scope: LedgerScope(session.subject, life: life))
        ledger.hasUnreadable = hasUnreadable
        ledger.apply(inputs)
        return ledger.day(at: moment)
    }

    /// What a day of its ledger can know of its connections, which decides the form of the page.
    public func knowledge(of day: LedgerDay) -> DayKnowledge {
        connections.knowledge(of: day)
    }

    /// The commands it ran in the time a day of its ledger covers, or `nil` where commands are not watched.
    public func commands(in day: LedgerDay) -> SessionCommands? {
        guard case let .began(began, coverage) = commands else { return nil }
        return SessionCommands(began: began, coverage: coverage, inputs: inputs, of: day)
    }

    /// The sensitive files it read in that time, or `nil` where files are not watched.
    public func reads(in day: LedgerDay) -> SessionReads? {
        guard case let .read(reads, coverage) = files else { return nil }
        return SessionReads(reads, coverage: coverage, of: day)
    }
}

extension AgentSessionReading: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<session reading>"
}
