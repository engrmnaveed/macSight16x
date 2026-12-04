// SPDX-License-Identifier: Apache-2.0

import Network

/// What the path monitor last said about the Mac's network path.
struct NetworkPathState: Sendable, Equatable {
    /// Whether there is a usable path.
    let connectivity: NetworkConnectivity

    /// Whether the system treats the path as expensive. Meaningful only while connected.
    let isExpensive: Bool

    /// Whether the path is constrained, as in Low Data Mode. Meaningful only while connected.
    let isConstrained: Bool

    /// Makes a state from its parts.
    init(connectivity: NetworkConnectivity, isExpensive: Bool, isConstrained: Bool) {
        self.connectivity = connectivity
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
    }

    /// Makes a state from what the monitor reported, or `nil` for a status this code does not know.
    init?(status: NWPath.Status, isExpensive: Bool, isConstrained: Bool) {
        let connectivity: NetworkConnectivity
        switch status {
        case .satisfied: connectivity = .connected
        case .unsatisfied: connectivity = .notConnected
        case .requiresConnection: connectivity = .needsConnection
        @unknown default: return nil
        }
        self.init(connectivity: connectivity, isExpensive: isExpensive, isConstrained: isConstrained)
    }

    /// Makes a state from a path the monitor reported, or `nil` for a status this code does not know.
    init?(_ path: NWPath) {
        self.init(status: path.status, isExpensive: path.isExpensive, isConstrained: path.isConstrained)
    }
}
