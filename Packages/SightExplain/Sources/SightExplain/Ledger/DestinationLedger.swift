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
/// **What its totals claim.** They are of the time the ledger covers: the day from `start` on, or for a session the
/// part of it the session ran for (`LedgerScope`). Where something may have been missed in that time, by the rule the
/// Agents list has too (`CoveredTime`), every total is the least there may have been (`LedgerEntry`).
///
/// **The order inputs come in** changes nothing, inside one call or across calls, as long as a connection's records
/// come in the order of their moments, and none after the one that ends it. Inside one call any order will do.
///
/// **What it holds.** The open connections, up to a limit; one tally a place, up to a limit, whose lists have limits of
/// their own; and the gaps, up to a limit. So it never grows with a day's connections, and what is past a limit is
/// counted (`Limits`): the places past theirs are added up in `LedgerDay.rest`. Of a place that is not kept it holds
/// nothing that says where the place is (`LedgerEntry`).
public struct DestinationLedger: Sendable {
    /// When the day began: at its midnight, or when the person erased the activity later that day
    /// (`CoveredTime.dayStart(midnight:erased:)`).
    ///
    /// A session's ledger begins with the day too, never with the session, whose life its scope says
    /// (`LedgerScope.Life`). Begun when Sight first saw a session already running, it would read whole though what the
    /// session did before is not known: a day that begins at that very moment is one the session was watched through.
    public let start: Date

    /// Whose connections it counts.
    public let scope: LedgerScope

    /// How much it lists and follows.
    public let limits: Limits

    /// The time its totals speak of.
    private let time: CoveredTime

    /// The open connections, whoever made them: one can come into the scope later, and its earlier records count.
    private(set) var followed: [ConnectionID: LedgerConnection] = [:]

    /// The connections in the scope that ended in the day, by place.
    private(set) var ended: LedgerPlaces

    private var gaps: LedgerNames<LedgerGap>

    /// The stretches seen only at looks, in the time covered or not: one still going on when it was given may have
    /// been over before that time, as a later account of it says.
    private var looks: LedgerNames<LedgerLooks>

    /// Whether a connection told of at looks was seen in the time covered (`LedgerCoverage.hasSightings`).
    private var hasSightings = false

    private var coverage = LedgerCoverageTally()
    private var reading = LedgerReading()
    private var notFollowed = 0

    /// Makes a ledger with nothing in it, for the day that began at `start`.
    public init(start: Date, scope: LedgerScope = .wholeDay, limits: Limits = .standard) {
        self.start = start
        self.scope = scope
        self.limits = limits
        time = CoveredTime(dayStart: start, life: scope.life)
        ended = LedgerPlaces(limits: limits)
        gaps = LedgerNames(limit: limits.gaps)
        looks = LedgerNames(limit: limits.gaps)
    }

    /// Applies inputs, in any order that keeps to the contract above. A gap of the process stream changes nothing.
    public mutating func apply(_ inputs: some Sequence<BurstGrouper.Input>) {
        let inputs = Array(inputs)
        var arrivals: [BurstGrouper.Arrival] = []
        for (offset, input) in inputs.enumerated() {
            if case let .watermark(watermark) = input {
                reading.note(watermark)
            } else if case let .lookedOnly(stretch) = input {
                looks.add(LedgerLooks(stretch))
            } else if let arrival = BurstGrouper.Arrival(input, at: offset) {
                arrivals.append(arrival)
            }
        }
        arrivals.sort { $0.comesBefore($1) }
        for arrival in arrivals {
            switch inputs[arrival.offset] {
            case let .connection(record): receive(record)
            case let .gap(gap) where time.holds(gap.gap): gaps.add(LedgerGap(gap.gap))
            case .gap, .watermark, .lookedOnly: break
            }
        }
    }

    /// The day as the inputs so far give it.
    public var day: LedgerDay {
        var places = ended
        var tally = coverage
        for connection in followed.values where scope.holds(connection.user) {
            places.count(connection, carried: carried(by: connection), start: start)
            tally.count(connection)
        }
        let coverage = coverage(tally)
        // One rule for every total of the ledger: what may have been missed may have gone to any place.
        let allLeast = coverage.mayHaveMissed
        let entries = places.listed.compactMap { place, tally in
            tally.entry(account: place.account, allLeast: allLeast).map { (order: LedgerOrder(place), entry: $0) }
        }
        return LedgerDay(
            start: start,
            scope: scope,
            entries: entries
                .sorted { ($0.entry.firstSeen, $0.order) < ($1.entry.firstSeen, $1.order) }
                .map(\.entry),
            rest: places.rest(allLeast: allLeast),
            coverage: coverage
        )
    }

    private func coverage(_ tally: LedgerCoverageTally) -> LedgerCoverage {
        LedgerCoverage(
            time: time,
            existence: tally.existence,
            processes: tally.processes,
            names: tally.names,
            bytes: tally.bytes,
            longestInterval: tally.longestInterval,
            gaps: gaps.items.map(\.key.gap),
            gapsLeftOut: gaps.leftOut,
            looks: looks.items.map(\.stretch).filter { time.holds($0) },
            looksLeftOut: looks.leftOut,
            hasSightings: hasSightings,
            readThrough: reading.value,
            notFollowed: notFollowed
        )
    }

    // MARK: One connection

    /// Follows a connection while it is open, and counts it for good once it has ended.
    private mutating func receive(_ record: ConnectionActivity) {
        if let sightings = CoveredTime.sightings(of: record), time.holds(sightings) {
            hasSightings = true
        }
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
            ended.count(connection, carried: carried(by: connection), start: start)
            coverage.count(connection)
        }
    }

    /// What a connection carried in the day. Its counts are the whole of it only when its start was seen or lay before
    /// the day, and its end, if it has one, was seen. What a gap can have hidden is the whole day's to say (`day`).
    private func carried(by connection: LedgerConnection) -> LedgerBytes {
        let wasOpenBefore = connection.firstSeen < start
        return connection.carried.bytes(
            wasOpenBefore: wasOpenBefore,
            sawAll: (wasOpenBefore || connection.firstSeenIsStart) && (connection.end?.isExact ?? true)
        )
    }
}

extension DestinationLedger: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger>"
}
