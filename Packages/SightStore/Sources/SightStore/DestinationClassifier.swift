// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import SightNet

/// Says what kind of destination a connection went to, for the hours that are kept for a year and never name a host or
/// an address (store.md §15.10). The app makes one from the knowledge base it reads at its start, or from the one that
/// lists nothing when that file cannot be used.
public struct DestinationClassifier: Sendable {
    private let knowledge: DestinationKnowledgeBase

    /// Makes one that names the services of a knowledge base.
    public init(_ knowledge: DestinationKnowledgeBase) {
        self.knowledge = knowledge
    }

    /// The class of a destination, and the key of its service when that is what it is.
    ///
    /// Only what the destination's own key holds counts. A name a program merely claimed is never in it, so it never
    /// makes a service of an address. A service matched through a domain it shares with its customers says who serves
    /// the host and not whose content it is, so screens show the host and never the service (destinations.md §6.4):
    /// with no host to show, the hour says "unrecognized".
    func classify(_ key: DestinationKey) -> (destinations: DestinationClass, service: String?) {
        switch key.kind {
        case .thisMac: return (.thisMac, nil)
        case .notKept: return (.notKept, nil)
        case .address: return (.unrecognized, nil)
        case .boundHost:
            guard let host = HostName(observedBytes: key.payload.span),
                  case let .service(match) = knowledge.lookUp(host), !match.isShared
            else { return (.unrecognized, nil) }
            return (.service, match.service.key.rawValue)
        }
    }
}
