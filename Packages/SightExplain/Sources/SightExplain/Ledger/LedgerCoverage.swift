// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// How much of the time a ledger covers Sight could see (`LedgerScope`), which decides what may be said of it as a
/// whole: that nothing is listed is not that nothing happened.
///
/// What the providers cover is read from the connections the ledger counts, so **a day with no connection says nothing
/// of it** (the sets are empty): whether "nothing yet" may be said of such a day is the source's own capabilities' to
/// answer.
public struct LedgerCoverage: Sendable, Equatable {
    /// How the providers of the connections counted learn that a connection was made at all: each coverage any of them
    /// had. Only `[.exact]` says that none was missed.
    public let existence: Set<Coverage>

    /// How they learn whose a connection was.
    public let processes: Set<Coverage>

    /// How they learn the name of the far end.
    public let names: Set<Coverage>

    /// How they learn how much a connection carried.
    public let bytes: Set<Coverage>

    /// The longest time between two looks of a provider that looks at intervals, or `nil` when none of them does. A
    /// connection shorter than this can have been missed.
    public let longestInterval: Duration?

    /// The gaps in the connection stream that lie in the time covered or in part of it, whole, in time order, at most
    /// `DestinationLedger.Limits.gaps` of them. A gap of the process stream is not one: connections were still
    /// observed through it.
    public let gaps: [ObservationGap]

    /// How many more gaps there were; one given twice counts twice.
    public let gapsLeftOut: Int

    /// Whether Sight saw from the start of the time covered: not a session that was already running when Sight first
    /// saw it.
    public let startWasSeen: Bool

    /// How far the connection stream has been read, or why that is not known.
    public let readThrough: Observed<Date>

    /// Records of open connections the ledger could not follow, because more connections were open than the stream
    /// contract allows (`ProviderStream.openRecordLimit`): a count of records, not of connections. Such a connection is
    /// counted once it ends.
    public let notFollowed: Int

    /// Makes the coverage of a day.
    public init(
        existence: Set<Coverage>,
        processes: Set<Coverage>,
        names: Set<Coverage>,
        bytes: Set<Coverage>,
        longestInterval: Duration?,
        gaps: [ObservationGap],
        gapsLeftOut: Int,
        startWasSeen: Bool,
        readThrough: Observed<Date>,
        notFollowed: Int
    ) {
        self.existence = existence
        self.processes = processes
        self.names = names
        self.bytes = bytes
        self.longestInterval = longestInterval
        self.gaps = gaps
        self.gapsLeftOut = gapsLeftOut
        self.startWasSeen = startWasSeen
        self.readThrough = readThrough
        self.notFollowed = notFollowed
    }

    /// Whether connections may have been made in the time covered that the ledger does not count, whatever told of
    /// those it does: every count and every amount is then the least there may have been.
    ///
    /// A gap whose reason says that nothing can have been missed in it is not one that hides any
    /// (`GapReason.mayHaveMissed`); one that is not listed is taken to be.
    public var mayHaveMissed: Bool {
        !startWasSeen || gapsLeftOut > 0 || notFollowed > 0 || gaps.contains(where: \.reason.mayHaveMissed)
    }

    /// Whether a count of the connections, or of the places they went, may be said without "at least" or a line that
    /// says what was missed: the system told of every one, and of whose it was, and nothing in the time covered was
    /// missed. False for a day with no connection, which says nothing of its providers.
    public var countsEveryConnection: Bool {
        existence == [.exact] && processes == [.exact] && !mayHaveMissed
    }
}
