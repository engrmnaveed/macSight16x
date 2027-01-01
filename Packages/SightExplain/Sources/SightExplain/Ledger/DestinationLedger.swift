// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The day's connections rolled up by the places they went, kept up to date from the inputs the timeline is grouped
/// from (`BurstGrouper.Input`): the one roll-up by destination in the product, for the whole day, one actor or one
/// session.
///
/// **What it counts.** Each connection of its scope that was known to be open at any moment from `start` on, once, as
/// its latest record gives it: one still open, or last known to be open since (`ConnectionActivity.lastKnownOpen`), so
/// none that was only found gone in the day. Of one that was open when the day began, what it carried since. The day
/// has no end here: whoever keeps a ledger starts a new one at midnight, and also when inputs already given are to be
/// taken back, as when the list of browsers changes, since nothing is ever taken out of a ledger.
///
/// **What its totals claim.** They are of the time the ledger covers: the day from `start` on, or for a session the
/// part of it the session ran for (`LedgerScope`), until the moment the day is asked for. Where something may have been
/// missed in that time, by the rule the Agents list has too (`CoveredTime`), or was not read yet, every total is the
/// least there may have been (`LedgerEntry`).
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

    /// Whether some of what is stored of the day is not among the inputs, because it could not be read
    /// (`DayTelling.unreadable`). No input says so, so whoever keeps the ledger does. Every total is then the least
    /// there may have been.
    public var hasUnreadable = false

    /// The time its totals speak of.
    private let time: CoveredTime

    /// The open connections, whoever made them: one can come into the scope later, and its earlier records count.
    private(set) var followed: [ConnectionID: LedgerConnection] = [:]

    /// The connections in the scope that ended in the day, by place.
    private(set) var ended: LedgerPlaces

    private var gaps: LedgerNames<LedgerGap>

    /// The times in which Sight went on looking and was only at one of its two limits (`StreamGap.looksWentOn`), in the
    /// time covered or not, each as long as it was ever told. Two of them can be one time (`joinedLimits`).
    private var limitTimes: LedgerNames<LedgerLimitTime>

    /// When the latest gap began, in the time covered or not and listed or not: nobody saw what was open then again.
    private var latestGapStart: Date?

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
        limitTimes = LedgerNames(limit: limits.gaps)
        looks = LedgerNames(limit: limits.gaps)
    }

    /// Applies inputs, in any order that keeps to the contract above. A gap of the process stream changes nothing, but
    /// for a time in which Sight was at one of its two limits: that is listed with the gaps, and what is open now does
    /// not go by it, since the looks went on. It comes again as it grows, and its latest end stands.
    public mutating func apply(_ inputs: some Sequence<BurstGrouper.Input>) {
        let inputs = Array(inputs)
        var arrivals: [BurstGrouper.Arrival] = []
        for (offset, input) in inputs.enumerated() {
            if case let .watermark(watermark) = input {
                reading.note(watermark)
            } else if case let .lookedOnly(stretch) = input {
                looks.add(LedgerLooks(stretch))
            } else if case let .gap(gap) = input, gap.looksWentOn {
                limitTimes.add(LedgerLimitTime(gap))
            } else if let arrival = BurstGrouper.Arrival(input, at: offset) {
                arrivals.append(arrival)
            }
        }
        arrivals.sort { $0.comesBefore($1) }
        for arrival in arrivals {
            switch inputs[arrival.offset] {
            case let .connection(record): receive(record)
            case let .gap(gap): receive(gap)
            case .watermark, .lookedOnly: break
            }
        }
    }

    /// The day at a moment, as the inputs so far give it. The moment is the one the reader asks of, by its own clock:
    /// where the inputs say that the connections were read less far, the day is not whole (`LedgerCoverage.isBehind`).
    public func day(at moment: Date, recordingHeld: Bool = false) -> LedgerDay {
        var places = ended
        var tally = coverage
        let openNow = openNow
        for connection in followed.values where scope.holds(connection.user) {
            places.count(
                connection,
                carried: connection.carried.bytes,
                start: start,
                isOpenNow: openNow?.holds(lastSeen: connection.lastKnownOpen, interval: connection.interval) ?? false
            )
            tally.count(connection)
        }
        var coverage = coverage(tally, at: moment)
        coverage.recordingHeld = recordingHeld
        // One rule for every total of the ledger: what may have been missed may have gone to any place.
        let allLeast = coverage.mayHaveMissed
        let lastUser = places.lastUserOfOmissions
        let entries = places.listed.compactMap { place, tally in
            let shared = place.site == .webView || place.site == .notKept
            return tally.entry(account: place.account, allLeast: allLeast, lastUser: shared ? lastUser : nil)
                .map { (order: LedgerOrder(place), entry: $0) }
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

    /// The Agents list's rule for what is open now, read of the latest moment the connections were read through. `nil`
    /// where no watermark was given: then nothing says what "now" is, and no connection is open at it.
    private var openNow: OpenNow? {
        guard reading.isGiven else { return nil }
        return OpenNow(
            readThrough: reading.value,
            latestGapStart: latestGapStart,
            allowance: BurstGrouper.Configuration.standard.talkingAllowance
        )
    }

    private func coverage(_ tally: LedgerCoverageTally, at moment: Date) -> LedgerCoverage {
        LedgerCoverage(
            time: time,
            existence: tally.existence,
            processes: tally.processes,
            names: tally.names,
            bytes: tally.bytes,
            longestInterval: tally.longestInterval,
            gaps: (gaps.items.map(\.key) + joinedLimits.map(LedgerGap.Key.init)).sorted().map(\.gap),
            gapsLeftOut: gaps.leftOut + limitTimes.leftOut,
            looks: looks.items.map(\.stretch).filter { time.holds($0) },
            looksLeftOut: looks.leftOut,
            hasSightings: hasSightings,
            readThrough: reading.value,
            moment: moment,
            notFollowed: notFollowed,
            hasUnreadable: hasUnreadable
        )
    }

    /// The times at one of Sight's two limits, where two that overlap or lie less than a minute apart are one, from the
    /// first start to the last end: a person cannot tell the two limits apart, and is told when something may have been
    /// missed, not why. The minute is the one within which the provider joins two signs of one limit.
    ///
    /// Such a time is listed where one of those in it lies in the time covered or in part of it, and then whole, so
    /// that a session's page and the day's list speak of the same time.
    private var joinedLimits: [StreamGap] {
        var joined: [(gap: StreamGap, isCovered: Bool)] = []
        for next in limitTimes.items.map(\.gap) {
            let isCovered = time.holds(next)
            if let last = joined.last, next.from < last.gap.to.addingTimeInterval(Self.limitsJoinedWithin),
               let both = StreamGap(
                   stream: next.stream, from: last.gap.from, to: max(last.gap.to, next.to), reason: last.gap.reason
               )
            {
                joined[joined.count - 1] = (both, last.isCovered || isCovered)
            } else {
                joined.append((next, isCovered))
            }
        }
        return joined.filter(\.isCovered).map(\.gap)
    }

    /// The minute, in seconds (connections/sampling.md §5).
    private static let limitsJoinedWithin: TimeInterval = 60

    // MARK: One gap, one connection

    private mutating func receive(_ gap: StreamGap) {
        latestGapStart = max(latestGapStart ?? gap.from, gap.from)
        if time.holds(gap) {
            gaps.add(LedgerGap(gap))
        }
    }

    /// Follows a connection while it is open, and counts it for good once it has ended.
    private mutating func receive(_ record: ConnectionActivity) {
        if let sightings = CoveredTime.sightings(of: record), time.holds(sightings) {
            hasSightings = true
        }
        let before = followed.removeValue(forKey: record.id)
        var connection = before ?? LedgerConnection(record, start: start)
        if before != nil {
            connection.note(record)
        }
        if connection.isOpen {
            if before != nil || followed.count < limits.openConnections {
                followed[connection.id] = connection
            } else if scope.holds(connection.user) {
                notFollowed += 1
            }
        } else if connection.lastKnownOpen >= start, scope.holds(connection.user) {
            ended.count(connection, carried: connection.carried.bytes, start: start)
            coverage.count(connection)
        }
    }
}

extension DestinationLedger: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger>"
}
