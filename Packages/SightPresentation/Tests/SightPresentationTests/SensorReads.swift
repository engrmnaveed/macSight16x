// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightVitals

/// When the four sources macOS does not document are read, and when the parts' power has a figure, as the live sampler
/// and the live sources have it (docs/engineering/architecture.md §6.3, docs/engineering/vitals/component-power.md).
/// Told of each whole second of a run in order, with what is watched then.
///
/// - **The fans and the GPU** are read every second while watched, and every five seconds otherwise.
/// - **The temperatures and the parts' power** are read only while watched: at the next whole second once the source
///   has been asked what it can read, and then in its slots, every two seconds and every five. A source is asked when
///   it is first watched, and again when it has let go, ten seconds after the watching stopped. Watched again sooner,
///   it goes on in its slots.
/// - **A power is worked out between two reads** at least four and a half seconds apart. So the first read gives no
///   figure, and neither does one that comes too soon after it; the next is over the whole time since the first.
@MainActor
final class SensorReads {
    /// A source that is used only while watched.
    private struct OnlyWatched {
        let interval: Int
        var hasBeenAsked = false
        var unwatchedSince: Int?

        /// Whether it is read at a second.
        mutating func isRead(at second: Int, isWatched: Bool) -> Bool {
            guard isWatched else {
                let since = unwatchedSince ?? second
                unwatchedSince = since
                if second - since >= 10 {
                    hasBeenAsked = false
                }
                return false
            }
            unwatchedSince = nil
            guard hasBeenAsked else {
                hasBeenAsked = true
                return true
            }
            return second.isMultiple(of: interval)
        }
    }

    /// The four sources.
    static let sources: Set<MetricSourceID> = [
        TemperatureMetric.source, FanMetric.source, GPUMetric.source, ComponentPowerMetric.source,
    ]

    private var temperatures = OnlyWatched(interval: 2)
    private var partPower = OnlyWatched(interval: 5)

    /// The second of the read the next power is worked out from.
    private var baseline: Int?

    /// What is read at a second, given what is watched, for a sample's time and values.
    func samples(
        at second: Int,
        watched: Set<MetricSourceID>,
        time: Date,
        values: SystemValues
    ) -> [MetricSample] {
        var samples = SystemSample.undocumented(at: time, values).filter {
            watched.contains($0.source) || second.isMultiple(of: 5)
        }
        if temperatures.isRead(at: second, isWatched: watched.contains(TemperatureMetric.source)) {
            samples.append(SystemSample.temperature(at: time, values))
        }
        let readsPower = partPower.isRead(at: second, isWatched: watched.contains(ComponentPowerMetric.source))
        if !partPower.hasBeenAsked {
            baseline = nil
        }
        if readsPower {
            samples.append(SystemSample.partPower(at: time, hasPowerNow(at: second) ? values : .noPower))
        }
        return samples
    }

    private func hasPowerNow(at second: Int) -> Bool {
        guard let last = baseline else {
            baseline = second
            return false
        }
        guard Double(second - last) >= 4.5 else { return false }
        baseline = second
        return true
    }
}

extension SystemValues {
    /// A read of the parts' power that gives no figure.
    static let noPower: SystemValues = {
        var values = SystemValues()
        values.processorPower = { _ in nil }
        values.memoryPower = { _ in nil }
        values.neuralPower = { _ in nil }
        return values
    }()
}
