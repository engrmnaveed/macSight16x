// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import SightNet

/// What was counted of some connections, by the minute or the hour each was first seen in.
public struct FlowTally: Sendable, Hashable {
    /// How many there were.
    public let connections: Int

    /// Of how many the first sighting is when they started.
    public let exactStarts: Int

    /// How many have ended.
    public let ended: Int

    /// The bytes of those whose bytes are known, over their whole lives, or `nil` when no connection's are. Each sum is
    /// held at the greatest number the store can hold.
    public let bytes: ByteCounts?

    /// How many connections' bytes are not known, and so are not in `bytes`.
    public let bytesUnknown: Int
}

/// One actor's connections of a minute to one destination.
public struct FlowMinute: Sendable, Hashable {
    /// Where they went.
    public enum Destination: Sendable, Hashable {
        /// One destination, by its key: the not-kept key for far ends Sight chose not to store.
        case known(DestinationKey)
        /// Far ends that are not known. The connections' own records say why.
        case notKnown
    }

    /// The start of the minute, in Unix seconds of store time.
    public let minute: Int64

    /// The provider that reported them.
    public let source: ConnectionProviderID

    /// Who made them.
    public let actorID: ActorID

    /// The session they were made in, or `nil` when there is none.
    public let sessionID: SessionID?

    /// Where they went.
    public let destination: Destination

    /// What was counted.
    public let tally: FlowTally
}

/// One actor's connections of an hour to one class of destination. Never a host or an address.
public struct FlowHour: Sendable, Hashable {
    /// The start of the hour, in Unix seconds of store time.
    public let hour: Int64

    /// The provider that reported them.
    public let source: ConnectionProviderID

    /// Who made them.
    public let actorID: ActorID

    /// The session they were made in, or `nil` when there is none.
    public let sessionID: SessionID?

    /// What kind of destination they went to, as the knowledge base had it when the hour was last made. Not known where
    /// the store holds a class this version does not have, as one a later version wrote. One actor may have several
    /// such entries in an hour, one for each class.
    public let destinations: Observed<DestinationClass>

    /// The key of their service in the knowledge base, for `.service` alone, and `nil` for any other class.
    public let serviceKey: String?

    /// What was counted.
    public let tally: FlowTally
}

/// Minutes or hours of a span, as they stood at one moment, and who is named in them. The earliest come first; those
/// of one minute or one hour are in no order.
public struct FlowRollUpPage<Entry: Sendable & Hashable>: Sendable, Hashable {
    /// The minutes or the hours. One with no connection has no entry, whether nothing happened or nothing was observed
    /// (`FlowObservation` tells which).
    public let entries: [Entry]

    /// Everyone the entries name.
    public let actors: [ActorID: FlowActor]

    /// How many entries could not be read. They are left out of `entries`.
    public let unreadable: Int
}

public extension FlowRollUpPage where Entry == FlowHour {
    /// How many entries are of a class this version does not have. They are in `entries`, with their class not known:
    /// the connections were made all the same.
    var unclassified: Int {
        entries.count { !$0.destinations.isKnown }
    }
}
