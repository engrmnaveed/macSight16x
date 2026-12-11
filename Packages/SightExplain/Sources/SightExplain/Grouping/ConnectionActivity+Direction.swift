// SPDX-License-Identifier: Apache-2.0

import SightCore

extension ConnectionActivity {
    /// Whether the record says that a process on this Mac opened the connection, from a provider that observed it: the
    /// direction is known outbound, and the provider did not work it out from other facts. The sampling provider
    /// infers a direction (`Coverage.inferred`), and reads as outbound what it cannot tell apart (a connection accepted
    /// through another process's listener, a UDP server), so its outbound is not known.
    var isKnownOutbound: Bool {
        direction == .known(.outbound) && coverage.direction != .inferred
    }
}
