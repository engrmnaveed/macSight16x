// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightUI
import SightVitals

/// What the network dropdown shows (A7c; docs/engineering/views.md §6.6, §6.7).
extension DropdownReadings {
    /// The rates received and sent over the hour, whether the Mac is not connected, and its interfaces. It is offline
    /// only while the network path reads not connected: a path that needs a connection, and one with no reading that
    /// stands for now, claim nothing.
    func network() async -> NetworkDropdown {
        let source = await source(NetworkMetrics.source)
        // A state, not a number: the unit only carries it to `VitalsMapping.connectivity`.
        let path = await recent(MetricID(NetworkMetrics.connectivity), .fraction, from: source)
        let connectivity = VitalsMapping.connectivity(path.series, availability: path.availability, at: now)
        return await NetworkDropdown(
            received: line(MetricID(NetworkMetrics.receivedRate), .bytesPerSecond, from: source),
            sent: line(MetricID(NetworkMetrics.sentRate), .bytesPerSecond, from: source),
            isOffline: connectivity == .notConnected,
            ports: provider.facts(NetworkFacts.self).map { $0.interfaces.map(Self.port) },
            now: now
        )
    }

    /// An interface as the private address needs it: whether it counts as a port, unknown until the system has said
    /// what it is, whether it is up, and its addresses, which stay observed text.
    static func port(_ interface: NetworkInterfaceFacts) -> NetworkDropdown.Port {
        NetworkDropdown.Port(
            isCounted: interface.kind.map(\.countsTowardTotals),
            isUp: interface.isUp,
            ipv4Addresses: interface.ipv4Addresses.map { ObservedString($0.text) },
            ipv6Addresses: interface.ipv6Addresses.map { ObservedString($0.text) }
        )
    }
}
