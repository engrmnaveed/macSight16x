// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// From the sampler's words to the views' (docs/engineering/views.md §1): availability from a source's capabilities,
/// points field for field, how long a reading stands for now, and the states the views read as words: memory pressure,
/// connectivity, and the battery's state and condition.
public enum VitalsMapping {
    /// Whether a metric can be read, from its source's capabilities as last reported: `nil` is not answered yet. A
    /// source that is available but does not cover the metric cannot read it, with no cause given.
    public static func availability(of metric: MetricName, in capabilities: SourceCapabilities?) -> VitalAvailability {
        guard let capabilities else { return .notAnsweredYet }
        if let reason = capabilities.unavailableReason {
            return .unavailable(unavailableReason(reason))
        }
        return capabilities.coverage(of: metric) == .unavailable ? .unavailable(nil) : .available
    }

    /// The views' word for why a source cannot read.
    public static func unavailableReason(_ reason: SourceUnavailableReason) -> VitalUnavailableReason {
        switch reason {
        case .hardwareAbsent: .notOnThisMac
        case .interfaceMissing: .notSupportedBySystem
        }
    }

    /// A view's point from the sampler's, field for field.
    public static func point(_ point: MetricPoint) -> VitalPoint {
        VitalPoint(time: point.time, reading: point.value)
    }

    /// How often, in seconds, a source was read when its newest reading was taken, which sets how long that reading
    /// stands for now (`VitalSeries.isRecent(_:at:)`).
    ///
    /// The interval in force is the rule's while watched or otherwise. A reading taken before the source was last
    /// watched was taken at the slower interval, so it is judged by that one until a reading at the faster one comes;
    /// a value then does not read as too old in the second after the meter is seen again. A source not read at all
    /// while nobody watches is judged by its interval while watched.
    public static func readInterval(
        rule: SamplingRule,
        isWatched: Bool,
        newestReadAt newest: Date?,
        watchedSince: Date?
    ) -> TimeInterval {
        let watched = rule.whileWatched
        let slower = rule.otherwise ?? watched
        let readWatched = isWatched && (newest.map { time in watchedSince.map { time >= $0 } ?? true } ?? true)
        return (readWatched ? watched : slower) / .seconds(1)
    }

    /// Memory pressure as the views show it, from `MemoryMetric.pressure`'s series.
    ///
    /// The source reports pressure only once it has changed since the source was made, so a reading of not reported
    /// is not read yet, which is not a failed read (docs/engineering/vitals/memory.md §3.3). Inside a gap, or with a
    /// reading too old to stand for now, there is no reading; a value that is not one of the three levels is no
    /// reading too.
    public static func memoryPressure(
        _ series: VitalSeries,
        availability: VitalAvailability,
        at now: Date
    ) -> MemoryPressureState {
        switch availability {
        case .notAnsweredYet:
            return .notReadYet
        case let .unavailable(reason):
            return .unavailable(reason)
        case .available:
            guard series.openGap(at: now) == nil else { return .noReading }
            guard let current = series.current(at: now) else { return .notReadYet }
            switch current.reading {
            case .unknown(.notCovered):
                return .unavailable(nil)
            case .unknown(.notReported):
                return .notReadYet
            case let .known(value):
                guard series.isRecent(current, at: now) else { return .noReading }
                return pressure(value)
            }
        }
    }

    /// Pressure in the views' words from its reading: one of the three levels, or no reading.
    private static func pressure(_ value: Double) -> MemoryPressureState {
        switch state(value, as: MemoryPressure.self) {
        case .normal: .normal
        case .warning: .elevated
        case .critical: .high
        case nil: .noReading
        }
    }

    /// Whether the Mac has a usable network path now, from `NetworkMetrics.connectivity`'s series, or `nil` when there
    /// is no current reading to say: not read yet, unavailable, inside a gap, too old, or not one of the three states.
    /// `nil` claims nothing (`GlanceStatusText.detail(connectivity:)`).
    public static func connectivity(
        _ series: VitalSeries,
        availability: VitalAvailability,
        at now: Date
    ) -> NetworkConnectivity? {
        guard availability == .available,
              series.openGap(at: now) == nil,
              let current = series.current(at: now),
              series.isRecent(current, at: now),
              case let .known(value) = current.reading
        else { return nil }
        return state(value, as: NetworkConnectivity.self)
    }

    /// What the battery is doing as its dropdown shows it, from `BatteryMetric.state` now. A reading that is not one of
    /// the four states is no reading.
    static func batteryState(_ metric: VitalMetric, at now: Date) -> BatteryDropdown.State {
        switch metric.state(at: now) {
        case .notReadYet: .notReadYet
        case let .unavailable(reason): .unavailable(reason)
        case .noReading: .noReading
        case let .value(value): batteryState(value)
        }
    }

    /// The battery's state in the dropdown's words from its reading: one of the four, or no reading.
    private static func batteryState(_ value: Double) -> BatteryDropdown.State {
        switch state(value, as: BatteryState.self) {
        case .onBattery: .onBattery
        case .charging: .charging
        case .full: .full
        case .notCharging: .notCharging
        case nil: .noReading
        }
    }

    /// The battery's condition as its dropdown shows it, from `BatteryMetric.health` now, or `nil` where the battery
    /// does not publish one, and until its source has answered whether it does. A reading that is not one of the
    /// conditions is no reading.
    static func batteryCondition(_ metric: VitalMetric, at now: Date) -> BatteryDropdown.Condition? {
        guard metric.availability == .available else { return nil }
        return switch metric.state(at: now) {
        case .notReadYet: .notReadYet
        case .unavailable: nil
        case .noReading: .noReading
        case let .value(value): batteryCondition(value)
        }
    }

    /// The battery's condition in the dropdown's words from its reading: one of the five, or no reading.
    private static func batteryCondition(_ value: Double) -> BatteryDropdown.Condition {
        switch state(value, as: BatteryHealth.self) {
        case .good: .good
        case .fair: .fair
        case .poor: .poor
        case .checkBattery: .checkBattery
        case .permanentFailure: .permanentFailure
        case nil: .noReading
        }
    }

    /// A state's case from its reading: a whole number that is one of the type's raw values, or `nil`.
    private static func state<State: RawRepresentable<Int>>(_ value: Double, as _: State.Type) -> State? {
        Int(exactly: value).flatMap(State.init(rawValue:))
    }
}
