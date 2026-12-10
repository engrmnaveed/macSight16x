// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

public extension Destination {
    /// A host name the connecting program supplied, which nothing ties to the address. A sentence never states it as
    /// where the connection went (policy-engine §3.1); from 4× it may show it as what the connection says.
    struct ClaimedName: Sendable, Equatable {
        /// The host name. Untrusted text that passed the one host-name rule.
        public let host: HostName

        /// Where the name came from.
        public let source: NameSource

        /// Whether the name came beside an offer of Encrypted Client Hello that nothing confirms, so that it may stand
        /// in for a hidden one. Words about it always say "may" (copy guide §5, "Why a name is hidden").
        public let mayBeCover: Bool

        /// Makes a claim, or refuses a source that ties the name to the address (`InputRefusal.nameIsBound`), or a
        /// cover mark on a source that is not a TLS server name (`InputRefusal.coverNotFromTLS`).
        public init(host: HostName, source: NameSource, mayBeCover: Bool) throws(InputRefusal) {
            guard NameBinding(source) == .claimed else { throw .nameIsBound }
            guard !mayBeCover || source == .tlsClientHello else { throw .coverNotFromTLS }
            self.host = host
            self.source = source
            self.mayBeCover = mayBeCover
        }
    }
}
