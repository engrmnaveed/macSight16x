// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Synchronization

/// A made-up GPU driver's registry entry, in the shape spike S2 recorded. No value comes from a real Mac.
enum GPUFixtures {
    /// The statistics: the two keys the project reads, and beside them some it does not, which nothing may ask for.
    static var statistics: [String: Any] {
        [
            "Alloc system memory": 3_000_000_000,
            "Device Utilization %": 37,
            "In use system memory": 800_000_000,
            "Renderer Utilization %": 35,
            "Tiler Utilization %": 12,
        ]
    }

    /// An entry that publishes these statistics, and other keys nothing may ask for.
    static func entry(_ statistics: Any = GPUFixtures.statistics) -> NotingDictionary {
        NotingDictionary(noting: [
            "PerformanceStatistics": statistics,
            "gpu-core-count": 10,
            "model": "Made-up GPU",
        ])
    }

    static func statistics(_ values: [String: Any]) -> GPUStatistics? {
        GPUStatistics.read(from: ScriptedRegistry(entry(values)).find)
    }
}

/// A registry that gives a scripted entry, or none, for each search and then repeats the last, and notes every class
/// it is asked for.
final class ScriptedRegistry: Sendable {
    private struct State {
        var entries: [NotingDictionary?]
        var classes: [String] = []
    }

    private let state: Mutex<State>

    init(_ entries: NotingDictionary?...) {
        state = Mutex(State(entries: entries))
    }

    /// Every class asked for, in order, once for each time.
    var classes: [String] {
        state.withLock { $0.classes }
    }

    /// Gives this entry, or none, from now on.
    func set(_ entry: NotingDictionary?) {
        state.withLock { $0.entries = [entry] }
    }

    /// The registry as a source sees it.
    var find: DeviceRegistry.Finder {
        { [self] className in
            let entry = state.withLock { state in
                state.classes.append(className)
                return state.entries.count > 1 ? state.entries.removeFirst() : state.entries[0]
            }
            return entry.map { entry in KeyedValues { entry[$0] } }
        }
    }
}
