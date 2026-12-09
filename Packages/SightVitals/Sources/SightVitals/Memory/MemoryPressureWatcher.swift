// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore

/// Follows the system's memory-pressure level through a dispatch memory-pressure source, for as long as it lives.
///
/// The source reports changes only. No documented interface gives the level when the watcher starts, so the level is
/// unknown until it first changes (docs/engineering/vitals/memory.md). Each change also asks the sampler for a read
/// at the next whole second, so it reaches subscribers within a second even when nobody watches memory.
final class MemoryPressureWatcher: Sendable {
    private let level: MemoryPressureLevel
    /// The run's requests, which every change asks for a read through.
    let requests = WatcherRequests()
    /// The dispatch source, cancelled when the watcher goes. Internal rather than private only so that a test can
    /// see that it was cancelled.
    let pressureSource: any DispatchSourceMemoryPressure

    /// Starts watching. Events are handled on a shared utility queue; each handler only stores the level and asks
    /// for a read.
    init() {
        let level = MemoryPressureLevel()
        let requests = requests
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: .global(qos: .utility)
        )
        // Weak, so the handler does not keep its own source alive; the watcher's deinit cancels the source.
        source.setEventHandler { [weak source, level] in
            guard let source else { return }
            Self.handle(source.data, level: level, requests: requests)
        }
        self.level = level
        pressureSource = source
        source.activate()
    }

    deinit {
        pressureSource.cancel()
    }

    /// What the handler does with an event: it stores the level and asks for a read, and nothing more.
    static func handle(
        _ event: DispatchSource.MemoryPressureEvent,
        level: MemoryPressureLevel,
        requests: WatcherRequests
    ) {
        level.record(event)
        requests.readSoon()
    }

    /// The latest level reported, or unknown before the first change.
    var current: Observed<MemoryPressure> {
        level.current
    }
}
