// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Where a connection goes, as one record gives it: both ends and the host's name. The store fixes the three at a
/// connection's first record.
struct FlowFarEnd: Sendable, Hashable {
    /// The other end.
    let remote: FlowFact<Endpoint>

    /// The end on this Mac.
    let local: FlowFact<Endpoint>

    /// The other end's name and its source.
    let hostName: FlowFact<ObservedHostName>
}

extension FlowFarEnd: RedactedPrinting {
    /// A fixed placeholder. Addresses, ports and host names are never printed.
    static let placeholder = "<far end>"
}
