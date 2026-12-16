// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI

/// Volumes and dropdowns built for the disk dropdown's tests (A7d), around the sample day's "now".
enum DiskDropdownFixture {
    static let now = DiskDropdownSamples.now

    /// The chart's window: the hour that ends now.
    static let window = DateInterval(start: now.addingTimeInterval(-3600), end: now)

    /// A size metric read once, `age` seconds before now, every `readInterval` seconds; or one that has read nothing
    /// yet when `value` is `nil`.
    static func size(_ value: Double?, readInterval: TimeInterval = 10, age: TimeInterval = 1) -> VitalMetric {
        let points = value.map { [VitalPoint(time: now.addingTimeInterval(-age), reading: .known($0))] } ?? []
        return VitalMetric(
            unit: .bytes,
            availability: .available,
            series: VitalSeries(readInterval: readInterval, points: points)
        )
    }

    /// A rate metric read once a second before now.
    static func rate(_ value: Double) -> VitalMetric {
        VitalMetric(
            unit: .bytesPerSecond,
            availability: .available,
            series: VitalSeries(
                readInterval: 1,
                points: [VitalPoint(time: now.addingTimeInterval(-1), reading: .known(value))]
            )
        )
    }

    /// A volume. A `nil` name is one the system did not give; `startup` and `isInternal` are known.
    static func volume(
        _ name: String?,
        instance: String,
        startup: Bool = false,
        isInternal: Bool? = true,
        free: Double? = 412e9,
        total: Observed<Int64> = .known(994_000_000_000)
    ) -> DiskDropdown.Volume {
        volume(name, instance: instance, startup: startup, isInternal: isInternal, available: size(free), total: total)
    }

    /// A volume with any metric for its free space.
    static func volume(
        _ name: String?,
        instance: String,
        startup: Bool = false,
        isInternal: Bool? = true,
        available: VitalMetric,
        total: Observed<Int64> = .known(994_000_000_000)
    ) -> DiskDropdown.Volume {
        DiskDropdown.Volume(
            instance: ObservedString(instance),
            name: name.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            isStartup: .known(startup),
            isInternal: isInternal.map { .known($0) } ?? .unknown(.notReported),
            available: available,
            total: total
        )
    }

    /// A dropdown around some volumes, with the sample's rates and top users.
    static func dropdown(
        _ volumes: Observed<[DiskDropdown.Volume]>,
        read: VitalMetric = DiskDropdownSamples.read,
        write: VitalMetric = DiskDropdownSamples.write,
        topUsers: Observed<ProcessList> = DiskDropdownSamples.disk.topUsers
    ) -> DiskDropdown {
        DiskDropdown(read: read, write: write, volumes: volumes, topUsers: topUsers, now: now)
    }

    /// The volumes of a dropdown as it shows them, or none while they are not known.
    static func volumes(of model: DiskDropdown) -> [DiskDropdown.Volume] {
        if case let .known(volumes) = model.volumes {
            volumes
        } else {
            []
        }
    }

    /// A dropdown around some volumes that are known.
    static func dropdown(_ volumes: [DiskDropdown.Volume]) -> DiskDropdown {
        dropdown(.known(volumes))
    }
}
