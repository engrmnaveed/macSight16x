// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// One line's worth of activity: connections by one subject to one destination, in one class of line, close together
/// in time. `BurstGrouper` makes them; a later template words them.
///
/// It carries facts, never words, and leaves it to the template to choose which time a line shows (ruling L4): its
/// first sighting, its last activity and its newest connection's first sighting.
///
/// Every connection is in exactly one burst. A connection whose line becomes stricter while it is open (a hold, or a
/// stop, after it started flowing) moves to the burst of that line, and the facts below that are about connections
/// ("connections", amounts, tools, hosts, first contact) count the connections in the burst now. Its times, subject and
/// destination are those of every connection that has been in it, so that a line keeps its identity.
///
/// A figure is known only when every connection's figure is known. Printing a burst gives a placeholder.
public struct Burst: Sendable, Equatable {
    /// Which burst it is.
    public let id: BurstID

    /// Who made the connections, as the latest record in the burst gives it.
    public let subject: Subject

    /// Where they went, as the record that opened the burst gives it. Its connections share its key: the service, the
    /// host named by something tied to the address, the address with the reason it has no name, or this Mac's port.
    public let destination: Destination

    /// The class of line, and for a held one the hold.
    public let line: Line

    /// How many connections are in the burst. Zero only when every one moved to a stricter line.
    public let connections: Int

    /// Connections the grouper could not follow, because more connections were open than the stream contract allows
    /// (`ProviderStream.openRecordLimit`). A later record of one counts as a new connection, so while this is above
    /// zero `connections` may count one connection twice, and the amounts are not known.
    public let untracked: Int

    /// How many bytes the connections sent and received in all. Known only when every connection has ended with
    /// known counts and the grouper followed each one.
    public let bytes: Observed<ByteCounts>

    /// The earliest first sighting of any connection that has been in the burst, and whether it was a start.
    public let firstSighting: Sighting

    /// The latest first sighting of any connection that has been in the burst, and whether it was a start.
    public let newestSighting: Sighting

    /// The latest moment any record in the burst reported: a last sighting or an end.
    public let lastActivity: Date

    /// How many of its connections are open as far as the providers know.
    public let openConnections: Int

    /// Until when the burst reads as talking now, or `nil` when it has no open connection seen since the last gap.
    public let talking: Talking?

    /// Whether this was the first time Sight saw the subject, and this Mac, contact the destination.
    public let firstContact: FirstContacts

    /// The programs that made the connections.
    public let tools: Tools

    /// The hosts the connections were named by.
    public let hosts: Hosts

    /// Why and when the burst stopped taking connections, or `nil` while it still takes them.
    public let seal: Seal?

    /// Whether the burst is over: sealed, with every connection in it ended. A closed burst never changes again.
    public var isClosed: Bool {
        seal != nil && openConnections == 0
    }

    /// Whether the burst reads as talking at the watermark: it has an open connection, seen since the last gap,
    /// within the provider's interval and the allowance of the watermark's reading of the connection stream.
    public func isTalking(at watermark: Watermark) -> Bool {
        switch talking {
        case nil:
            false
        case .whileOpen:
            true
        case let .through(time):
            if case let .known(through) = watermark.observedThrough(.connections) {
                through <= time
            } else {
                false
            }
        }
    }
}

public extension Burst {
    /// A first sighting, and whether it was the moment the connection started.
    struct Sighting: Sendable, Equatable {
        /// When the provider first saw the connection.
        public let time: Date

        /// Whether that was its start. False when sampled: it had already started, so it is never called a start.
        public let isStart: Bool
    }

    /// Whether the burst was a first contact, for the subject and for this Mac: known true when any connection in it
    /// was one, unknown when none was and Sight does not know for one of them, and known false otherwise.
    struct FirstContacts: Sendable, Equatable {
        /// The first time Sight saw this subject contact the destination.
        public let forActor: Observed<Bool>

        /// The first time Sight saw any program on this Mac contact the destination.
        public let forMac: Observed<Bool>
    }

    /// Until when a burst with an open connection reads as talking now.
    enum Talking: Sendable, Equatable {
        /// For as long as a connection stays open: a provider that tells of every change, and of every end, as it
        /// happens (`ConnectionActivity.interval` is `nil`) saw it.
        case whileOpen

        /// Until the connection stream has been read past this time: the latest last sighting of an open connection,
        /// plus its provider's interval and the allowance.
        case through(Date)
    }
}

extension Burst: PlaceholderPrinting {
    /// A fixed placeholder. The names, hosts and addresses are never printed.
    public static let placeholder = "<burst>"
}
