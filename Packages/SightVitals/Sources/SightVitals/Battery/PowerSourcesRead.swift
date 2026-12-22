// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How the battery and power sources read the system's power sources: through one reader, one read at a time off the
/// shared pool, and on the same sampling rule.
struct PowerSourcesRead: Sendable {
    /// How often both sources ask to be read: every five seconds while watched, every minute otherwise. Charge and
    /// time remaining move by about a percent or a minute at a time, so reading them every second would show nothing
    /// new, and would ask the power management daemon five times as often (docs/engineering/vitals/battery.md).
    static let rule = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))

    /// How many times a source tries before it concludes the system gives no power source information at all.
    static let attempts = 3

    private let read: @Sendable () -> PowerSourcesSnapshot?
    private let pause: Duration

    /// Runs every read. Each one waits on the power management daemon, so it runs here rather than on the shared
    /// pool. The sources made with one `PowerSourcesRead` share it: a call the daemon never answers holds one thread
    /// for both, and neither source waits behind the other's read for longer than the reader's patience.
    let reader: OffPoolReader

    /// The newest read, which the sources share when they ask at the same moment, as they do on every wakeup of the
    /// sampler: one call to the daemon then serves both.
    private let shared = PowerSourcesShared()

    /// Reads through `read`, which returns `nil` when the system gave no power source information, on `reader`,
    /// waiting `pause` between attempts when a source tries more than once.
    init(
        read: @escaping @Sendable () -> PowerSourcesSnapshot?,
        pause: Duration,
        reader: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.power-sources")
    ) {
        self.read = read
        self.pause = pause
        self.reader = reader
    }

    /// Reads this Mac's power sources, and its battery's registry entry when it has a battery, waiting a quarter of a
    /// second between attempts. One reader for the app: the battery and power sources share it.
    static let live = PowerSourcesRead(
        read: { PowerSourcesReader.read()?.addingRegistry(from: BatteryRegistryReader.read) },
        pause: .milliseconds(250)
    )

    /// What one attempt to read came to.
    enum Attempt: Sendable, Equatable {
        /// The system answered.
        case answered(PowerSourcesSnapshot)
        /// The read ran, and the system gave no power source information.
        case noInformation
        /// The read says nothing about the system: the caller's task was cancelled, or a read ahead of this one has
        /// been stuck for longer than the reader's patience.
        case notRead
    }

    /// Makes one attempt, after the reads ahead of it. When a read that started after this caller asked has
    /// already finished by its turn, the caller takes that read's result and no second call is made.
    func attempt() async -> Attempt {
        let read = read
        let shared = shared
        let asked = shared.readsStarted
        do {
            let snapshot = try await reader.run { shared.snapshot(askedAfter: asked, read: read) }
            return snapshot.map(Attempt.answered) ?? .noInformation
        } catch {
            return .notRead
        }
    }

    /// Reads once, or returns `nil` when that read did not work, whatever the reason.
    func once() async -> PowerSourcesSnapshot? {
        guard case let .answered(snapshot) = await attempt() else { return nil }
        return snapshot
    }

    /// How a request that may try several times ended.
    enum Outcome: Sendable, Equatable {
        /// A read worked.
        case answered(PowerSourcesSnapshot)
        /// Every attempt ran and failed: the system gives no power source information at all.
        case unanswered
        /// The request was cut short: its task was cancelled, or a read ahead of it has been stuck for longer than
        /// the reader's patience. Nothing is concluded from it.
        case interrupted
    }

    /// Reads up to `attempts` times, `pause` apart, until one works, so a single failed read is not taken for a
    /// missing interface. The pause suspends; it holds no thread. A request that is cancelled, or that finds the
    /// reader held by a stuck read, stops at once and says so, rather than conclude the interface is missing from
    /// reads that never ran.
    func untilAnswered() async -> Outcome {
        for attempt in 1 ... Self.attempts {
            switch await self.attempt() {
            case let .answered(snapshot):
                return .answered(snapshot)
            case .notRead:
                return .interrupted
            case .noInformation where attempt == Self.attempts:
                return .unanswered
            case .noInformation:
                do {
                    // Checked before pausing, so a cancelled request stops whatever the pause.
                    try Task.checkCancellation()
                    try await Task.sleep(for: pause)
                } catch {
                    return .interrupted
                }
            }
        }
        return .unanswered
    }
}
