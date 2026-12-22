// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads the Mac's thermal level from `ProcessInfo.thermalState`, a documented property on every Mac
/// (docs/engineering/vitals/thermal.md).
public struct ThermalSource: MetricSource {
    /// The source's identifier.
    public let id = ThermalMetric.source

    private let read: @Sendable () -> ProcessInfo.ThermalState

    /// Makes a source that reads this Mac's thermal level.
    public init() {
        self.init { ProcessInfo.processInfo.thermalState }
    }

    /// Makes a source that reads the level through `read`.
    init(read: @escaping @Sendable () -> ProcessInfo.ThermalState) {
        self.read = read
    }

    /// The level, exact, on the standard rule. Always available: the property is on every macOS the app supports.
    public func capabilities() async -> SourceCapabilities {
        SourceCapabilities(coverage: [ThermalMetric.level: .exact])
    }

    /// Reads the level once. A level this version of the app does not know is unknown, never the nearest one it does.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let level = ThermalLevel(read())
        return [MetricID(ThermalMetric.level): level.map { .known(Double($0.rawValue)) } ?? .unknown(.notReported)]
    }
}
