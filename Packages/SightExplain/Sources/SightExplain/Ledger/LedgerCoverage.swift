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
    /// The time the ledger covers.
    public let time: CoveredTime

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
    /// `DestinationLedger.Limits.gaps` of them. A gap of the process stream is not one, since connections were still
    /// observed through it, but for the times in which Sight was at one of its two limits (`StreamGap.looksWentOn`), at
    /// most as many again: a program that was missed or went unread then took its connections with it.
    public let gaps: [StreamGap]

    /// How many more gaps there were; one given twice, or told again as it grew, counts twice, and one at a limit of
    /// Sight's counts in the time covered or not.
    public let gapsLeftOut: Int

    /// The stretches seen only at looks that lie in the time covered or in part of it, whole, in time order, at most as
    /// many as gaps.
    public let looks: [LookedOnly]

    /// How many times a stretch was given past the most the ledger lists, in the time covered or not.
    public let looksLeftOut: Int

    /// Whether a connection told of at looks was seen in the time covered, whoever made it. It proves a stretch seen
    /// only at looks, listed or not.
    public let hasSightings: Bool

    /// How far the connection stream has been read, or why that is not known.
    public let readThrough: Observed<Date>

    /// The moment the day is given at (`DestinationLedger.day(at:)`): what it says is said of the time until then.
    public let moment: Date

    /// Records of open connections the ledger could not follow, because more connections were open than the stream
    /// contract allows (`ProviderStream.openRecordLimit`): a count of records, not of connections. Such a connection is
    /// counted once it ends.
    public let notFollowed: Int

    /// Whether some of what is stored of the day could not be read (`DestinationLedger.hasUnreadable`), so that there
    /// may have been more connections than the ledger was told of.
    public let hasUnreadable: Bool
    var recordingHeld = false

    /// Makes the coverage of a day.
    public init(
        time: CoveredTime,
        existence: Set<Coverage>,
        processes: Set<Coverage>,
        names: Set<Coverage>,
        bytes: Set<Coverage>,
        longestInterval: Duration?,
        gaps: [StreamGap],
        gapsLeftOut: Int,
        looks: [LookedOnly],
        looksLeftOut: Int,
        hasSightings: Bool,
        readThrough: Observed<Date>,
        moment: Date,
        notFollowed: Int,
        hasUnreadable: Bool
    ) {
        self.time = time
        self.existence = existence
        self.processes = processes
        self.names = names
        self.bytes = bytes
        self.longestInterval = longestInterval
        self.gaps = gaps
        self.gapsLeftOut = gapsLeftOut
        self.looks = looks
        self.looksLeftOut = looksLeftOut
        self.hasSightings = hasSightings
        self.readThrough = readThrough
        self.moment = moment
        self.notFollowed = notFollowed
        self.hasUnreadable = hasUnreadable
    }

    /// Whether the connection stream was read less far than the time covered reaches at that moment, by more than two
    /// minutes (`CoveredTime.isBehind(readThrough:at:)`): connections made since may not be in the ledger.
    public var isBehind: Bool {
        time.isBehind(readThrough: readThrough, at: moment)
    }

    /// Whether connections may have been made in the time covered that the ledger does not count, whatever told of
    /// those it does: every count and every amount is then the least there may have been.
    ///
    /// The time covered says so (`CoveredTime`), as it does for the Agents list's totals, and so does a stream that is
    /// behind. A gap or a stretch of looks that is not listed is taken to hide some, and so is a record the ledger
    /// could not follow, and what is stored and could not be read.
    public var mayHaveMissed: Bool {
        // The ledger asked the time of each sighting as it came, and keeps only the answer.
        recordingHeld || gapsLeftOut > 0 || looksLeftOut > 0 || notFollowed > 0
            || hasUnreadable || hasSightings || isBehind
            || time.mayHaveMissed(gaps: gaps, looks: looks, sightings: [])
    }

    /// Whether no provider of the connections counted can name a far end, so that the day is one of addresses alone. By
    /// what the providers cover and never by what the day holds, so that a day does not change from one kind to the
    /// other with a row (the lead's ruling R3 on M2-13). False for a day with no connection, which says nothing of its
    /// providers.
    public var hasNoNames: Bool {
        names == [.unavailable]
    }

    /// Whether no provider of the connections counted can say how much one carried. As `hasNoNames`.
    public var hasNoAmounts: Bool {
        bytes == [.unavailable]
    }

    /// Whether a count of the connections, or of the places they went, may be said without "at least" or a line that
    /// says what was missed: the system told of every one, and of whose it was, and nothing in the time covered was
    /// missed or is still to be read. False for a day with no connection, which says nothing of its providers.
    public var countsEveryConnection: Bool {
        existence == [.exact] && processes == [.exact] && !mayHaveMissed
    }
}
