// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// Whether this Mac is offline at a moment, for Activity's Offline banner (F2; views.md §13.8).
///
/// It reads the network path's state the vitals sampler already records (`NetworkMetrics.connectivity`), as System's
/// Offline notice and Glance's second line read it, and adds no system interface of its own. Offline only when the
/// newest recent reading says not connected; no reading, an old one, a gap or an unavailable source claims nothing.
public struct ActivityConnectivity: Sendable {
    /// Whether the Mac had no network path at a moment.
    let isOffline: @Sendable (Date) async -> Bool

    /// Makes a reading from a function. For tests.
    init(isOffline: @escaping @Sendable (Date) async -> Bool) {
        self.isOffline = isOffline
    }

    /// The reading of the network path from the vitals provider the app samples, live or in demo mode.
    public static func vitals(_ provider: any VitalsProvider) -> ActivityConnectivity {
        ActivityConnectivity { now in
            let source = NetworkMetrics.source
            let capabilities = await provider.capabilities()
            guard let capability = capabilities[source] else { return false }
            let reader = SourceReader(
                provider: provider,
                id: source,
                capabilities: capability,
                isWatched: false,
                watchedSince: nil,
                since: now.addingTimeInterval(-(60 + SourceReader.slowest(capability) + VitalSeries.holdSlack + 1))
            )
            let gaps = await reader.gaps().filter { $0.from <= now }
            let connected = await reader.metric(NetworkMetrics.connectivity, .fraction, gaps: gaps)
            let state = VitalsMapping.connectivity(connected.series, availability: connected.availability, at: now)
            return state == .notConnected
        }
    }
}
