// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What every actor's connections add up to today, from the inputs the timeline groups (`BurstGrouper.Input`), so that
/// the Agents list and Activity say the same of the same connections (B6; the copy guide's "Actors today").
///
/// Each connection counts once, as its latest record has it: its actor, its destination, what it has sent so far. The
/// records are read in the order the grouper reads them (`BurstGrouper.Arrival`), so they may come in any order, and
/// what is one place is what the timeline has as one (`BurstKey.Destination`).
///
/// **What a figure claims.** A figure is exact when every connection it counts was: that it happened, whose it was and,
/// for a sum, how much it carried (`ConnectionCoverage`). One connection only sampled, or one with no count, makes it a
/// lower bound, which the list's words say with "at least" (`Sentence.serviceTotals`). A gap in the connection stream
/// is not counted in any figure: it is a time of its own, which the timeline has a line for. **Today** is what the
/// caller's inputs cover, which begin with the day.
///
/// The inputs are read whole each time, since a source gives the day whole each time: so a clock set back or a new day
/// needs nothing done here.
public struct ActorsToday: Sendable {
    /// How far the streams have been read, or `nil` when the inputs do not say.
    public let watermark: Watermark?

    /// Every actor that connected, in the order of each one's first record.
    public let actors: [ActorToday]

    /// The end of the latest gap in either stream, or `nil` when there was none: quiet is never counted from before it
    /// (`IdleRule`).
    public let latestGapEnd: Date?

    /// Where each actor is among `actors`.
    private let places: [BurstKey.Subject: Int]

    /// Adds up a day's inputs, which may come in any order.
    public init(_ inputs: some Sequence<BurstGrouper.Input>) {
        self.init(inputs, configuration: .standard)
    }

    /// Adds up a day's inputs as a grouper with this configuration reads them: only its allowance is used.
    init(_ inputs: some Sequence<BurstGrouper.Input>, configuration: BurstGrouper.Configuration) {
        let inputs = Array(inputs)
        var followed: [FollowedConnection] = []
        var places: [ConnectionID: Int] = [:]
        var latestGap: ObservationGap?
        let order = inputs.indices
            .compactMap { BurstGrouper.Arrival(inputs[$0], at: $0) }
            .sorted { $0.comesBefore($1) }
        for (number, arrival) in order.enumerated() {
            switch inputs[arrival.offset] {
            case let .connection(record):
                if let place = places[record.id] {
                    followed[place].follow(record, order: number)
                } else {
                    places[record.id] = followed.count
                    followed.append(FollowedConnection(record, order: number))
                }
            case let .gap(gap):
                // Only a gap of the connection stream has a moment (`Input.moment`), so only one comes here.
                if latestGap.map({ $0.from <= gap.gap.from }) ?? true {
                    latestGap = gap.gap
                }
            case .watermark:
                break
            }
        }
        var watermark: Watermark?
        var latestGapEnd: Date?
        for input in inputs {
            switch input {
            case .connection:
                break
            case let .gap(gap):
                latestGapEnd = max(latestGapEnd ?? gap.gap.to, gap.gap.to)
            case let .watermark(mark):
                watermark = mark
            }
        }
        self.watermark = watermark
        self.latestGapEnd = latestGapEnd
        actors = Self.actors(of: followed) { connection in
            watermark.map {
                connection.isOpenNow(at: $0, latestGap: latestGap, allowance: configuration.talkingAllowance)
            } ?? false
        }
        self.places = Dictionary(
            actors.enumerated().map { (BurstKey.Subject($0.element.subject), $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// An actor's connections today, of the same session and account, or `nil` when it made none.
    public func actor(_ subject: Subject) -> ActorToday? {
        places[BurstKey.Subject(subject)].map { actors[$0] }
    }

    /// One actor's connections, as they are added up.
    private struct Share {
        /// The actor as the latest record names it, and where that record is among the records.
        var subject: Subject
        var order: Int
        var sum = ConnectionSum()
        var isOnlineNow = false
        var latestActivity: Date
    }

    private static func actors(
        of followed: [FollowedConnection],
        isOpenNow: (FollowedConnection) -> Bool
    ) -> [ActorToday] {
        var shares: [Share] = []
        var places: [BurstKey.Subject: Int] = [:]
        for connection in followed {
            let subject = connection.record.subject
            let place = places[BurstKey.Subject(subject)] ?? shares.count
            if place == shares.count {
                places[BurstKey.Subject(subject)] = place
                shares.append(Share(
                    subject: subject,
                    order: connection.order,
                    latestActivity: connection.latestActivity
                ))
            }
            shares[place].sum.add(connection)
            shares[place].latestActivity = max(shares[place].latestActivity, connection.latestActivity)
            if connection.order > shares[place].order {
                shares[place].order = connection.order
                shares[place].subject = subject
            }
            shares[place].isOnlineNow = shares[place].isOnlineNow || isOpenNow(connection)
        }
        return shares.map {
            ActorToday(
                subject: $0.subject,
                sum: $0.sum,
                isOnlineNow: $0.isOnlineNow,
                latestActivity: $0.latestActivity
            )
        }
    }
}

extension ActorsToday: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<actors today>"
}
