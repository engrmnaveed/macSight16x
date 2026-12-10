// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

public extension Destination {
    /// A host name tied to the address a connection goes to, which a sentence may state as the destination.
    ///
    /// Only a source `NameBinding` calls bound can make one. Today that is the flow's own name: a DNS answer and a TLS
    /// server name are the program's to supply, so they are claims (`ClaimedName`).
    struct BoundName: Sendable, Equatable {
        /// The host name. Untrusted text that passed the one host-name rule.
        public let host: HostName

        /// Where the name came from.
        public let source: NameSource

        /// Makes a bound name, or refuses a source the program supplies (`InputRefusal.nameIsClaimed`).
        public init(host: HostName, source: NameSource) throws(InputRefusal) {
            guard NameBinding(source) == .bound else { throw .nameIsClaimed }
            self.host = host
            self.source = source
        }
    }
}
