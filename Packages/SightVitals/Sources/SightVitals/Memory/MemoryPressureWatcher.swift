// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore

/// Follows the system's memory-pressure level through a dispatch memory-pressure source, for as long as it lives.
///
/// The source reports changes only. No documented interface gives the level when the watcher starts, so the level is
/// unknown until it first changes (docs/engineering/vitals/memory.md).
final class MemoryPressureWatcher: Sendable {
    private let level: MemoryPressureLevel
    private let source: any DispatchSourceMemoryPressure

    /// Starts watching. Events are handled on a shared utility queue; each handler only stores the level.
    init() {
        let level = MemoryPressureLevel()
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: .global(qos: .utility)
        )
        // Weak, so the handler does not keep its own source alive; the watcher's deinit cancels the source.
        source.setEventHandler { [weak source, level] in
            guard let source else { return }
            level.record(source.data)
        }
        self.level = level
        self.source = source
        source.activate()
    }

    deinit {
        source.cancel()
    }

    /// The latest level reported, or unknown before the first change.
    var current: Observed<MemoryPressure> {
        level.current
    }
}
