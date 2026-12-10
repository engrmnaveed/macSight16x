// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// Demo mode's vitals as the app passes them in: the provider and its clock's "now". `SightPresentation` does not
/// import demo mode.
public struct DemoVitalsInput: Sendable {
    /// The demo provider (`DemoSession.vitals`).
    public let provider: any VitalsProvider

    /// The demo clock's time (`DemoSession.clock.now`).
    public let now: @Sendable () -> Date

    /// Makes the input from demo mode's provider and clock.
    public init(provider: any VitalsProvider, now: @escaping @Sendable () -> Date) {
        self.provider = provider
        self.now = now
    }
}

/// Opens the vitals history store, feeds it from a provider until its task is cancelled, then closes it. When the
/// store cannot be opened, it says so in the log and returns, and the app runs without history. The app passes it in:
/// `SightPresentation` does not import the store.
public typealias VitalsStoreSession = @Sendable (any VitalsProvider) async -> Void

/// Makes the app's vitals provider and its "now" in one place, and runs what goes with them.
///
/// **Live**, the seven sources (`liveSources()`) on a `VitalsSampler` on the continuous clock, whose `run()` goes in a
/// task cancelled at `stop`; "now" is the Mac's clock; and the history store, opened off the main actor and fed from
/// the sampler. **Demo mode** (docs/decisions.md #41) takes the provider and "now" it is given and nothing else: it
/// makes no source, runs no sampler and opens no store. The source factory and the store session are closures, so
/// demo mode never calls them.
@MainActor
public final class VitalsWiring {
    /// Where vitals are read from: the sampler, or demo mode's hour.
    public let provider: any VitalsProvider

    /// The provider's "now": the Mac's clock live, the demo clock in demo mode.
    public let now: @Sendable () -> Date

    /// Whether this is demo mode.
    public let isDemo: Bool

    private let runSampler: (@Sendable () async -> Void)?
    private let storeSession: VitalsStoreSession?
    private var tasks: [Task<Void, Never>] = []

    /// Makes the wiring: demo mode's when `demo` is given, otherwise live, with sources from `makeLiveSources` and
    /// history through `storeSession`.
    public init(
        demo: DemoVitalsInput?,
        makeLiveSources: () -> [any MetricSource] = VitalsWiring.liveSources,
        storeSession: @escaping VitalsStoreSession
    ) {
        if let demo {
            provider = demo.provider
            now = demo.now
            isDemo = true
            runSampler = nil
            self.storeSession = nil
        } else {
            let sampler = VitalsSampler(sources: makeLiveSources(), clock: ContinuousClock())
            provider = sampler
            now = { Date.now }
            isDemo = false
            runSampler = { await sampler.run() }
            self.storeSession = storeSession
        }
    }

    /// The seven live sources: CPU, memory, network, disk space, disk I/O, battery and power.
    public nonisolated static func liveSources() -> [any MetricSource] {
        [
            CPUSource(),
            MemorySource(),
            NetworkSource(),
            DiskSpaceSource(),
            DiskIOSource(),
            BatterySource(),
            PowerSource(),
        ]
    }

    /// Where the app keeps its database: a folder named for the app's bundle identifier in Application Support, and
    /// in it a file named for the product.
    public nonisolated static func storeLocation(inApplicationSupport folder: URL) -> URL {
        folder
            .appending(path: SightProduct.appBundleIdentifier, directoryHint: .isDirectory)
            .appending(path: SightProduct.shortName + ".sqlite", directoryHint: .notDirectory)
    }

    /// Starts the sampler and the store, live; in demo mode there is nothing to start. Each runs at utility priority,
    /// away from the main actor. Calling it again while they run does nothing.
    public func start() {
        guard tasks.isEmpty else { return }
        if let runSampler {
            tasks.append(Task.detached(priority: .utility) { await runSampler() })
        }
        if let storeSession {
            let provider = provider
            tasks.append(Task.detached(priority: .utility) { await storeSession(provider) })
        }
    }

    /// Stops the sampler and the store, and waits until both have ended, the store closed, or until `limit` has
    /// passed, whichever comes first, so a read or a write that does not return cannot hold the app from quitting.
    /// Returns whether both ended in time.
    @discardableResult
    public func stop(within limit: Duration) async -> Bool {
        let running = tasks
        tasks = []
        guard !running.isEmpty else { return true }
        for task in running {
            task.cancel()
        }
        let (outcome, finish) = AsyncStream.makeStream(of: Bool.self)
        Task.detached {
            for task in running {
                await task.value
            }
            finish.yield(true)
        }
        let timer = Task.detached {
            guard await (try? Task.sleep(for: limit)) != nil else { return }
            finish.yield(false)
        }
        var ended = false
        for await value in outcome {
            ended = value
            break
        }
        timer.cancel()
        finish.finish()
        return ended
    }
}
