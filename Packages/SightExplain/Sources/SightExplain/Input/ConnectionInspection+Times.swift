// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

public extension ConnectionInspection {
    /// When Sight first saw the destination contacted, by the connection's actor and by anything on this Mac, as far
    /// back as the caller's source holds.
    ///
    /// A source that holds no such date says so: the inspector then says whether the destination had been seen before
    /// (`ConnectionActivity.FirstContact`) and gives no date.
    struct FirstSightings: Sendable, Equatable {
        /// The first time for the actor.
        public let forActor: Observed<Date>

        /// The first time for this Mac.
        public let forMac: Observed<Date>

        /// Makes the first sightings.
        public init(forActor: Observed<Date>, forMac: Observed<Date>) {
            self.forActor = forActor
            self.forMac = forMac
        }
    }

    /// When a hold started and ended for this connection.
    ///
    /// Several connections can wait in one hold, each from its own moment, and one can close before the hold is
    /// answered. The times are this connection's own: from when it was held, to when the hold let go of it or it was
    /// over. An inspection refuses times outside the connection's life
    /// (`InspectionRefusal.holdOutsideConnection`).
    struct HoldSpan: Sendable, Equatable {
        /// When Sight held the connection.
        public let start: Observed<Date>

        /// When the hold ended for the connection, or `nil` while it waits.
        public let end: Observed<Date>?

        /// Makes a hold's span, or refuses one that ends before it starts
        /// (`InspectionRefusal.holdEndsBeforeItStarts`).
        public init(start: Observed<Date>, end: Observed<Date>?) throws(InspectionRefusal) {
            if case let .known(start) = start, case let .known(end) = end {
                // Written so that a time that is not a number is refused as well.
                guard end >= start else { throw .holdEndsBeforeItStarts }
            }
            self.start = start
            self.end = end
        }
    }
}

extension ConnectionInspection.HoldSpan {
    /// Whether the times that are known fall in the connection's own life: none before Sight first saw it, and none
    /// after it was over. One still open has no last moment, and its last sighting can be older than its hold.
    func isWithin(_ connection: ConnectionActivity) -> Bool {
        let last = connection.end == nil ? Date.distantFuture : connection.latestActivity
        return [start, end].allSatisfy { time in
            guard case let .known(time) = time else { return true }
            // Written so that a time that is not a number is refused as well.
            return time >= connection.firstSeen && time <= last
        }
    }
}

extension ConnectionInspection.FirstSightings {
    /// Whether the dates can be right beside a connection: none after the connection was first seen; the connection's
    /// own time where it is the first contact, and an earlier one where it is not; and the Mac's no later than the
    /// actor's.
    func agree(with connection: ConnectionActivity) -> Bool {
        if case let .known(actor) = forActor, case let .known(mac) = forMac, !(mac <= actor) {
            return false
        }
        return [(forActor, connection.firstContact.forActor), (forMac, connection.firstContact.forMac)]
            .allSatisfy { date, isFirst in
                guard case let .known(date) = date else { return true }
                return switch isFirst {
                case .known(true): date == connection.firstSeen
                case .known(false): date < connection.firstSeen
                case .unknown: date <= connection.firstSeen
                }
            }
    }
}
