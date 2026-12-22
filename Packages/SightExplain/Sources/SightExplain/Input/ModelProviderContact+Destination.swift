// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore

public extension ModelProviderContact {
    /// A process's connection as the rule for possible agents reads it, or `nil` if it does not show that a model
    /// provider was reached (actors-and-agents §5).
    ///
    /// Only a service the knowledge base recognizes from the address or a name tied to it, in the model providers'
    /// category, does. A name the program claimed, a domain many customers share (which reads as its host), an address,
    /// this Mac and a service of another category are none, whatever name came with them.
    ///
    /// The caller gives no connection of a browser's (`ProgramActivity.browser`), which this cannot tell.
    init?(by process: ProcessKey, to destination: Destination, firstSeen: Date, lastSeen: Date) {
        guard PossibleAgentEvidence.canBeAModelProvider(destination),
              case let .service(key, _, host) = destination.naming
        else { return nil }
        self.init(
            process: process,
            provider: ModelProviderKey(rawValue: key.rawValue),
            basis: host.isKnown ? .boundName : .address,
            firstSeen: firstSeen,
            lastSeen: lastSeen
        )
    }
}
