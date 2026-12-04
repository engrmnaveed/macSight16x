// SPDX-License-Identifier: Apache-2.0

/// Whether the Mac has a usable network path, as the Network framework's path monitor reports it. The raw value is
/// the reading of `NetworkMetrics.connectivity`.
public enum NetworkConnectivity: Int, Sendable, Codable, CaseIterable {
    /// No path can carry traffic: no interface is connected to a network.
    case notConnected = 0
    /// No path is available now, but making a connection may set one up, as a VPN that starts on demand does.
    case needsConnection = 1
    /// A path can carry traffic.
    case connected = 2
}
