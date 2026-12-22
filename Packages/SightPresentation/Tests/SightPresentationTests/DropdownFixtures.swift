// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals

/// Readings and facts for the network, disk and battery dropdowns' tests, and what a dropdown shown holds.
extension DropdownFeedTests {
    /// A Wi-Fi port that is up, with an address of each kind, and the loopback. The addresses are made up, from the
    /// documentation ranges.
    static let ports = NetworkFacts(interfaces: [
        port("en0", .known(.wifi), ipv4: ["192.0.2.24"], ipv6: ["2001:db8::24"]),
        port("lo0", .known(.other), ipv4: ["127.0.0.1"]),
    ])

    static func port(
        _ name: String,
        _ kind: Observed<NetworkInterfaceKind>,
        isUp: Bool = true,
        ipv4: [String] = [],
        ipv6: [String] = []
    ) -> NetworkInterfaceFacts {
        NetworkInterfaceFacts(
            name: ObservedString(name),
            kind: kind,
            isUp: isUp,
            ipv4Addresses: ipv4.map { NetworkAddress($0) },
            ipv6Addresses: ipv6.map { NetworkAddress($0) }
        )
    }

    /// What the network, the drives, the volumes and the battery read at a second after now: the first two every
    /// second, the volumes every ten and the battery every five.
    static func networkDiskAndBattery(at second: Int) -> [MetricSample] {
        let time = now.addingTimeInterval(Double(second))
        var samples = SystemSample.wakeup(at: time, SystemValues()).filter {
            [NetworkMetrics.source, DiskIOMetrics.source].contains($0.source)
        }
        if second.isMultiple(of: 5) {
            samples.append(SystemSample.battery(at: time, SystemValues()))
        }
        if second.isMultiple(of: 10) {
            samples.append(space(at: time))
        }
        return samples
    }

    /// The two volumes' space in one reading, as the source reads them: 412 GB free of 994 GB, and 1.2 TB of 2 TB.
    static func space(at time: Date) -> MetricSample {
        MetricSample(source: DiskSpaceMetrics.source, time: time, readings: [
            MetricID(DiskSpaceMetrics.available, instance: GlanceTable.startup): .known(412e9),
            MetricID(DiskSpaceMetrics.total, instance: GlanceTable.startup): .known(994e9),
            MetricID(DiskSpaceMetrics.available, instance: GlanceTable.external): .known(1.2e12),
            MetricID(DiskSpaceMetrics.total, instance: GlanceTable.external): .known(2e12),
        ])
    }

    // MARK: - The model shown

    static func cpu(_ feed: GlanceFeed) -> CPUDropdown? {
        guard case let .cpu(model)? = feed.dropdown else { return nil }
        return model
    }

    static func memory(_ feed: GlanceFeed) -> MemoryDropdown? {
        guard case let .memory(model)? = feed.dropdown else { return nil }
        return model
    }

    static func network(_ feed: GlanceFeed) -> NetworkDropdown? {
        guard case let .network(model)? = feed.dropdown else { return nil }
        return model
    }

    static func disk(_ feed: GlanceFeed) -> DiskDropdown? {
        guard case let .disk(model)? = feed.dropdown else { return nil }
        return model
    }

    static func battery(_ feed: GlanceFeed) -> BatteryDropdown? {
        guard case let .battery(model)? = feed.dropdown else { return nil }
        return model
    }

    /// The volumes a disk dropdown lists, or none where they are not known.
    static func volumes(_ model: DiskDropdown) -> [DiskDropdown.Volume] {
        guard case let .known(volumes) = model.volumes else { return [] }
        return volumes
    }

    /// Every metric a dropdown holds.
    static func metrics(_ model: NetworkDropdown) -> [VitalMetric] {
        [model.received, model.sent]
    }

    static func metrics(_ model: DiskDropdown) -> [VitalMetric] {
        [model.read, model.write] + volumes(model).map(\.available)
    }

    static func metrics(_ model: BatteryDropdown) -> [VitalMetric] {
        [model.charge] + [model.maximumCapacity].compactMap(\.self)
    }
}
