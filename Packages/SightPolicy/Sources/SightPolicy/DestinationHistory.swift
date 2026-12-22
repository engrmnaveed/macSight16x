// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What the app has seen, compiled into the table because the filter keeps no history and does no I/O when a flow
/// starts (policy-engine §8, decision #50 h): the destinations each actor and this Mac have already reached, and each
/// actor's usual upload. The app chooses what to give, such as the last 30 days. The compiler keeps it only for actors
/// whose flows can be scored, holds each name as its registrable domain (or as the exact host where that domain's
/// record would cover other customers' names), and leaves out what does not fit the table (policy-engine §8.2): history
/// never stops a policy from compiling.
public struct DestinationHistory: Sendable, Hashable {
    /// The destinations each actor has already reached.
    public var byActor: [ActorRef: Set<KnownDestination>]

    /// The destinations any actor on this Mac other than a browser has already reached. The app never gives a browser's
    /// here: they are shown live and kept nowhere (decision #98), and the sentence of the signal that reads this says
    /// "no app on this Mac other than a browser".
    public var onThisMac: Set<KnownDestination>

    /// How many bytes each actor usually uploads to a new destination.
    public var usualUpload: [ActorRef: UInt64]

    /// Makes a history.
    public init(
        byActor: [ActorRef: Set<KnownDestination>],
        onThisMac: Set<KnownDestination>,
        usualUpload: [ActorRef: UInt64]
    ) {
        self.byActor = byActor
        self.onThisMac = onThisMac
        self.usualUpload = usualUpload
    }

    /// Nothing seen yet: every destination is new.
    public static let none = DestinationHistory(byActor: [:], onThisMac: [], usualUpload: [:])
}

/// A destination an actor has reached, keyed as newness is (the lead's ruling L8): the knowledge base's service,
/// else the registrable domain (or the exact host where that domain's record would cover other customers' names), else
/// the address.
public enum KnownDestination: Sendable, Hashable {
    /// A service of the knowledge base.
    case service(ServiceKey)
    /// A host name as observed: made only from observed text through `HostName`. The table holds its registrable
    /// domain, or the name itself if it has none, if a public suffix lies beneath that domain, if the name is on a
    /// domain many customers share, or if the suffix list is not known.
    case name(HostName)
    /// An address. An IPv4-mapped address is held as its IPv4 address.
    case address(InternetAddress)
}
