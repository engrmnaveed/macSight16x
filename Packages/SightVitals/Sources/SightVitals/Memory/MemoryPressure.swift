// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore

/// How short of memory the system says it is. The raw value is the reading of `MemoryMetric.pressure`.
///
/// The levels are the three of the dispatch memory-pressure source (`DISPATCH_MEMORYPRESSURE_NORMAL`, `_WARN` and
/// `_CRITICAL` in `dispatch/source.h`), the same three Activity Monitor draws in green, yellow and red.
public enum MemoryPressure: Int, Sendable, Codable, Hashable, CaseIterable {
    /// The system has memory to spare, or has returned to that state.
    case normal = 0
    /// The system is short of memory and has asked apps to use less.
    case warning = 1
    /// The system is critically short of memory.
    case critical = 2
}

extension MemoryPressure {
    /// The level a memory-pressure event reports, or unknown when it names no level or more than one.
    ///
    /// A source passes on every event that came since its handler last ran, joined into one mask. Two levels in one
    /// mask mean the level changed more than once, and the mask does not say in which order, so the level is not
    /// known until the next event.
    static func reported(by event: DispatchSource.MemoryPressureEvent) -> Observed<MemoryPressure> {
        let levels = [
            (DispatchSource.MemoryPressureEvent.normal, MemoryPressure.normal),
            (.warning, .warning),
            (.critical, .critical),
        ].filter { event.contains($0.0) }
        guard levels.count == 1, let level = levels.first?.1 else { return .unknown(.notReported) }
        return .known(level)
    }
}
