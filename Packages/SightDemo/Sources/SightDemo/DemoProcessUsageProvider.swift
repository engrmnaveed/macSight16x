// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The sample day's per-process figures at 10:02: the apps that use the most, with their processes, as the System
/// overview's table and the dropdowns' lists show them (M1-23).
///
/// One fixed snapshot (`SampleUsage`), given once the demo clock reaches "now", as the sampler gives its first pass
/// once it has made one: before that there is none, and a stream waits for it. It runs no sampler and lists no
/// process of the Mac it runs on.
///
/// It is not `DemoProcessProvider`, which plays the sample day's processes through the provider seam for the actors
/// and connections; this one gives the figures the vitals views read, whose protocol is the sampler's.
public struct DemoProcessUsageProvider: ProcessUsageProvider {
    private let snapshot: ProcessSnapshot
    private let clock: DemoClock

    /// Makes a provider of the scenario's snapshot, on `clock`.
    public init(scenario: DemoScenario, clock: DemoClock) {
        snapshot = SampleUsage.snapshot(for: scenario)
        self.clock = clock
    }

    /// The snapshot, once the clock has reached the sample day's "now"; `nil` before the first pass.
    public func latest() async -> ProcessSnapshot? {
        clock.now >= snapshot.time ? snapshot : nil
    }

    /// A new stream that starts with the snapshot when the clock has reached it, and otherwise waits for the clock to
    /// reach it. Nothing follows: the figures of the sample day do not change. A subscriber that falls behind keeps
    /// only the newest, as the sampler's does.
    public func updates() async -> AsyncStream<ProcessSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: ProcessSnapshot.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let snapshot = snapshot
        let clock = clock
        let feeder = Task {
            guard await clock.wait(until: snapshot.time), !Task.isCancelled else {
                continuation.finish()
                return
            }
            continuation.yield(snapshot)
            // The stream stays open, as the sampler's does, until the demo ends or the subscriber stops.
            _ = await clock.wait(until: .distantFuture)
            continuation.finish()
        }
        continuation.onTermination = { _ in feeder.cancel() }
        return stream
    }

    /// Accepted and ignored: the sample is the same whether anyone looks or not.
    public func setWatched(_: Bool) async {}
}
