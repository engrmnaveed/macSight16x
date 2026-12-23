// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The day's connections rolled up by the places they went, kept up to date from the inputs the timeline is grouped
/// from (`BurstGrouper.Input`): the one roll-up by destination in the product, for the whole day, one actor or one
/// session.
///
/// **What it counts.** Each connection of its scope that was open at any moment from `start` on, once, as its latest
/// record gives it. Of one that was open when the day began, what it carried since. The day has no end here: whoever
/// keeps a ledger starts a new one at midnight, and also when inputs already given are to be taken back, as when the
/// list of browsers changes, since nothing is ever taken out of a ledger.
///
/// **The order inputs come in** changes nothing, inside one call or across calls, as long as
///
/// - a connection's records come in the order of their moments, and none after the one that ends it, and
/// - a gap in the connection stream comes before the end of a connection that was open when the gap began.
///
/// Inside one call any order will do. The store's time order keeps both, but for one case: after its clock was moved
/// back, a gap can be written after an end that reads later than the gap began. That connection's amount then reads
/// exact where it should read at least.
///
/// **What it holds.** The open connections, up to a limit; one tally a place, whose lists have limits of their own; and
/// the gaps, up to a limit. So it grows with the places a day reaches and not with its connections, and what is past a
/// limit is counted (`Limits`). Of a place that is not kept it holds nothing that says where the place is
/// (`LedgerEntry`).
public struct DestinationLedger: Sendable {
    /// When the day began.
    public let start: Date

    /// Whose connections it counts.
    public let scope: LedgerScope

    /// How much it lists and follows.
    public let limits: Limits

    /// The open connections, whoever made them: one can come into the scope later, and its earlier records count.
    private(set) var followed: [ConnectionID: LedgerConnection] = [:]

    /// The connections in the scope that ended in the day, by place.
    private(set) var ended: [LedgerPlace: LedgerTally] = [:]

    private var gaps: LedgerNames<LedgerGap>
    private var coverage = LedgerCoverageTally()
    private var reading = LedgerReading()
    private var notFollowed = 0

    /// Makes a ledger with nothing in it, for the day that began at `start`.
    public init(start: Date, scope: LedgerScope = .wholeDay, limits: Limits = .standard) {
        self.start = start
        self.scope = scope
        self.limits = limits
        gaps = LedgerNames(limit: limits.gaps)
    }

    /// Applies inputs, in any order that keeps to the contract above. A gap of the process stream changes nothing.
    public mutating func apply(_ inputs: some Sequence<BurstGrouper.Input>) {
        let inputs = Array(inputs)
        var arrivals: [BurstGrouper.Arrival] = []
        for (offset, input) in inputs.enumerated() {
            if case let .watermark(watermark) = input {
                reading.note(watermark)
            } else if let arrival = BurstGrouper.Arrival(input, at: offset) {
                arrivals.append(arrival)
            }
        }
        arrivals.sort { $0.comesBefore($1) }
        for arrival in arrivals {
            switch inputs[arrival.offset] {
            case let .connection(record): receive(record)
            case let .gap(gap) where gap.gap.to >= start: gaps.add(LedgerGap(gap.gap))
            case .gap, .watermark: break
            }
        }
    }

    /// The day as the inputs so far give it.
    public var day: LedgerDay {
        var places = ended
        var coverage = coverage
        for connection in followed.values where scope.holds(connection.user) {
            places[connection.place, default: LedgerTally(connection.place, limits: limits)]
                .count(connection, carried: carried(by: connection), start: start)
            coverage.count(connection)
        }
        // A connection or a gap that is not listed can have carried or hidden some of any amount.
        let allLeast = notFollowed > 0 || gaps.leftOut > 0
        let entries = places.compactMap { place, tally in
            tally.entry(account: place.account, allLeast: allLeast).map { (order: LedgerOrder(place), entry: $0) }
        }
        return LedgerDay(
            start: start,
            scope: scope,
            entries: entries
                .sorted { ($0.entry.firstSeen, $0.order) < ($1.entry.firstSeen, $1.order) }
                .map(\.entry),
            coverage: LedgerCoverage(
                existence: coverage.existence,
                names: coverage.names,
                bytes: coverage.bytes,
                longestInterval: coverage.longestInterval,
                gaps: gaps.items.map(\.key.gap),
                gapsLeftOut: gaps.leftOut,
                readThrough: reading.value,
                notFollowed: notFollowed
            )
        )
    }

    // MARK: One connection

    /// Follows a connection while it is open, and counts it for good once it has ended.
    private mutating func receive(_ record: ConnectionActivity) {
        let before = followed.removeValue(forKey: record.id)
        var connection = before ?? LedgerConnection(record, start: start)
        if before != nil {
            connection.note(record, start: start)
        }
        if connection.isOpen {
            if before != nil || followed.count < limits.openConnections {
                followed[connection.id] = connection
            } else if scope.holds(connection.user) {
                notFollowed += 1
            }
        } else if connection.lastActivity >= start, scope.holds(connection.user) {
            let bytes = carried(by: connection)
            var tally = ended.removeValue(forKey: connection.place) ?? LedgerTally(connection.place, limits: limits)
            tally.count(connection, carried: bytes, start: start)
            ended[connection.place] = tally
            coverage.count(connection)
        }
    }

    /// What a connection carried in the day. Its counts are the whole of it only when its start was seen or lay before
    /// the day, no gap began while it was open, and its end, if it has one, was seen.
    private func carried(by connection: LedgerConnection) -> LedgerBytes {
        let wasOpenBefore = connection.firstSeen < start
        return connection.carried.bytes(
            wasOpenBefore: wasOpenBefore,
            sawAll: (wasOpenBefore || connection.firstSeenIsStart)
                && (connection.end?.isExact ?? true)
                && !gaps.beganDuring(connection)
        )
    }
}

private extension LedgerOrder {
    init(_ place: LedgerPlace) {
        self.init(bytes: place.orderBytes)
    }
}

extension DestinationLedger: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger>"
}
