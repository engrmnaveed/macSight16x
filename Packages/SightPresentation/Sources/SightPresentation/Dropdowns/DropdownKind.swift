// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightUI
import SightVitals

/// Which metric dropdown Glance shows (A7): one for each metric a tile of its strip can show. Sensors (A7f) have no
/// tile, and wait for their source.
public enum DropdownKind: String, Sendable, Hashable, CaseIterable {
    /// A7a.
    case cpu
    /// A7b.
    case memory
    /// A7c.
    case network
    /// A7d.
    case disk
    /// A7e.
    case battery

    /// The dropdown a strip's tile opens, or `nil` for a tile that has none: that tile stays a readout. Each of
    /// today's tiles has one.
    public init?(tile: GlanceVitalsTile.Kind) {
        switch tile {
        case .cpu: self = .cpu
        case .memory: self = .memory
        case .network: self = .network
        case .disk: self = .disk
        case .battery: self = .battery
        }
    }

    /// The strip's tiles that open a dropdown, which are the ones Glance makes buttons of (views.md §6.11).
    public static let tiles = Set(GlanceVitalsTile.Kind.allCases.filter { DropdownKind(tile: $0) != nil })

    /// The sources its values come from. The disk has two: the drives' activity, and the volumes' space.
    var sources: Set<MetricSourceID> {
        switch self {
        case .cpu: [CPUFacts.source]
        case .memory: [MemoryFacts.source]
        case .network: [NetworkMetrics.source]
        case .disk: [DiskIOMetrics.source, DiskSpaceMetrics.source]
        case .battery: [BatteryMetric.source]
        }
    }

    /// What its top users are ranked by, or `nil` for the network, which lists none: nothing says yet how much each app
    /// sends or receives (views.md §6.6).
    var topUsersMeasure: ProcessMeasure? {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        case .network: nil
        case .disk: .disk
        case .battery: .energy
        }
    }

    /// What Glance claims on the attention board while it shows: its sources, the process list only where it shows one,
    /// and the strip's sources, so the strip it goes back to finds its fourth tile's source read at its watched rule.
    func claim(keeping strip: Set<MetricSourceID>) -> AttentionBoard.Claim {
        AttentionBoard.Claim(sources: strip.union(sources), processes: topUsersMeasure != nil)
    }

    /// Its chart's lines, which are read for the hour once and then only for what is new.
    var lines: [MetricID] {
        switch self {
        case .cpu: [MetricID(CPUMetric.user), MetricID(CPUMetric.system)]
        case .memory: [MetricID(MemoryMetric.app), MetricID(MemoryMetric.wired), MetricID(MemoryMetric.compressed)]
        case .network: [MetricID(NetworkMetrics.receivedRate), MetricID(NetworkMetrics.sentRate)]
        case .disk: [MetricID(DiskIOMetrics.readRate), MetricID(DiskIOMetrics.writeRate)]
        case .battery: [MetricID(BatteryMetric.charge)]
        }
    }
}
