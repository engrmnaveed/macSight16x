// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What a session's connections carried over time, in slices of one length: the Network lane of its page (B7;
/// docs/engineering/views.md §14.11).
///
/// It is made from the inputs its ledger was, and from the ledger's day itself, so the lane and the figures beside it
/// speak of the same connections, over the same time, and are the least there may have been for the same reasons.
///
/// **Data stands in the slice in which it was counted.** A source counts what a connection has carried so far, so
/// between two counts Sight knows how much moved, and not when. Where the two are no further apart than a slice is
/// long, it stands at the second, at most one slice late. Where they are further apart it is in no slice, and each
/// slice it may have moved in is known in part or not at all. It is never spread over them, since that would draw a
/// guess as a fact. So the slices never add up to more than the ledger's total, and to exactly that where all are
/// exact.
///
/// **A slice in which something may have been missed is never whole,** and never reads as one where nothing moved: one
/// with a gap in it, one seen only at looks, one a connection with no count was open in, and one not read yet.
///
/// **A source that counts no data** (`ConnectionCoverage.bytes`) leaves nothing of that to draw, so for a session seen
/// only by one the slices say how many connections Sight saw (`Measure.connections`): how many of them were open at
/// some moment of the slice. That is a count of what was seen, and is whole though a short connection can have been
/// missed; a slice Sight did not look in, or not all through, is not known, or the least it saw.
public struct SessionTraffic: Sendable, Equatable {
    /// What a slice counts.
    public enum Measure: Sendable, Hashable, CaseIterable {
        /// Bytes, both ways together.
        case data
        /// Connections seen, where the source counts no bytes.
        case connections
    }

    /// How much, and how sure the figure is.
    public enum Amount: Sendable, Hashable {
        /// So much, zero included.
        case exact(UInt64)
        /// So much or more. Never zero.
        case atLeast(UInt64)
        /// Nothing says how much, or that there was nothing.
        case notKnown
    }

    /// A slice of the time.
    public struct Slice: Sendable, Hashable {
        /// When it begins.
        public let start: Date
        /// When it ends. The last one may end after the time drawn does.
        public let end: Date
        /// What it counts to.
        public let amount: Amount
    }

    /// What every slice counts.
    public let measure: Measure

    /// The slices, one after another from the start of the time drawn to its end.
    public let slices: [Slice]

    /// The traffic of the session a ledger's day is of, from the inputs the ledger was made from, in any order.
    public init(_ inputs: [BurstGrouper.Input], of day: LedgerDay) {
        let unseen = UnseenTime(inputs)
        let connections = SessionConnection.all(in: inputs, of: day)
        var lane = Lane(cut: SessionSlices(of: day))
        lane.leaveOpen(what: unseen.gaps, of: day.coverage)
        measure = Self.measure(connections, unseen)
        switch measure {
        case .data: lane.addData(of: connections, since: day.start, unseen)
        case .connections: lane.addSightings(of: connections, since: day.start)
        }
        slices = lane.slices
    }

    /// Connections are counted only where no source of the session's counts what one carries. With no connection yet,
    /// what is going on now says which kind the source is.
    private static func measure(_ connections: [SessionConnection], _ unseen: UnseenTime) -> Measure {
        guard !connections.isEmpty else {
            return unseen.looks.contains { $0.to == nil } ? .connections : .data
        }
        return connections.allSatisfy { $0.connection.coverage.bytes == .unavailable } ? .connections : .data
    }

    /// A slice as it is added up.
    private struct Tally {
        var total: UInt128 = 0
        /// Whether something may be missing from it.
        var isShort = false

        var amount: Amount {
            if !isShort, let number = UInt64(exactly: total) {
                return .exact(number)
            }
            return total == 0 ? .notKnown : .atLeast(UInt64(clamping: total))
        }
    }

    /// All the slices as they are added up.
    private struct Lane {
        let cut: SessionSlices
        var tallies: [Tally]

        init(cut: SessionSlices) {
            self.cut = cut
            tallies = Array(repeating: Tally(), count: cut.count)
        }

        var slices: [Slice] {
            tallies.enumerated().map { place, tally in
                let (start, end) = cut.bounds(of: place)
                return Slice(start: start, end: end, amount: tally.amount)
            }
        }

        private mutating func doubt(_ slices: Range<Int>) {
            for slice in slices {
                tallies[slice].isShort = true
            }
        }

        /// Leaves the slices short in which nobody watched, and those not read yet.
        mutating func leaveOpen(what gaps: [ObservationGap], of coverage: LedgerCoverage) {
            for gap in gaps where gap.reason.mayHaveMissed {
                doubt(cut.slices(from: gap.from, to: gap.to))
            }
            if coverage.isBehind {
                let read = if case let .known(through) = coverage.readThrough {
                    through
                } else {
                    cut.start
                }
                doubt(cut.slices(from: read, to: cut.end))
            }
        }

        /// Puts what each connection carried where it was counted. A stretch seen only at looks is never whole.
        mutating func addData(of connections: [SessionConnection], since start: Date, _ unseen: UnseenTime) {
            for look in unseen.looks {
                doubt(cut.slices(from: look.from, to: look.to ?? cut.end))
            }
            for seen in unseen.sightings {
                doubt(cut.slices(from: seen.lowerBound, to: seen.upperBound))
            }
            for connection in connections {
                let carried = connection.carried(since: start, until: cut.end, within: cut.length)
                for part in carried.parts {
                    tallies[cut.slice(countedAt: part.time)].total += part.bytes
                }
                for time in carried.doubts {
                    doubt(cut.nearestSlices(from: time.from, to: time.to))
                }
            }
        }

        /// Counts each connection in every slice it was seen open in.
        mutating func addSightings(of connections: [SessionConnection], since start: Date) {
            for connection in connections {
                let (from, to) = connection.openTime(since: start, until: cut.end)
                for slice in cut.slices(from: from, to: to) {
                    tallies[slice].total += 1
                }
            }
        }
    }
}

extension SessionSlices {
    /// The slices of the time a session's ledger covers, up to the moment it was asked for.
    init(of day: LedgerDay) {
        let time = day.coverage.time
        self.init(from: time.from, to: min(time.to ?? day.coverage.moment, day.coverage.moment))
    }
}
