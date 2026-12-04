// SPDX-License-Identifier: Apache-2.0

import Dispatch

/// How the battery and power sources read the system's power sources: through one reader, on a queue of their own,
/// and on the same sampling rule.
struct PowerSourcesRead: Sendable {
    /// How often both sources ask to be read: every five seconds while watched, every minute otherwise. Charge and
    /// time remaining move by about a percent or a minute at a time, so reading them every second would show nothing
    /// new, and would ask the power management daemon five times as often (docs/engineering/vitals/battery.md).
    static let rule = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))

    /// How many times a source tries before it concludes the system gives no power source information at all.
    static let attempts = 3

    /// Every read waits on the power management daemon, so it runs here rather than on the shared pool.
    private static let queue = DispatchQueue(label: "SightVitals.powersources", qos: .utility)

    private let read: @Sendable () -> PowerSourcesSnapshot?
    private let pause: Duration

    /// Reads through `read`, which returns `nil` when the power sources could not be read, waiting `pause` between
    /// attempts when a source tries more than once.
    init(read: @escaping @Sendable () -> PowerSourcesSnapshot?, pause: Duration) {
        self.read = read
        self.pause = pause
    }

    /// Reads this Mac's power sources, waiting a quarter of a second between attempts.
    static let live = PowerSourcesRead(read: PowerSourcesReader.read, pause: .milliseconds(250))

    /// Reads once, or returns `nil` when that read did not work.
    func once() async -> PowerSourcesSnapshot? {
        let read = read
        return await withCheckedContinuation { continuation in
            Self.queue.async {
                continuation.resume(returning: read())
            }
        }
    }

    /// How a request that may try several times ended.
    enum Outcome: Sendable, Equatable {
        /// A read worked.
        case answered(PowerSourcesSnapshot)
        /// Every attempt failed: the system gives no power source information at all.
        case unanswered
        /// The request was cancelled after a failed read and before the next attempt. Nothing is concluded from it.
        case cancelled
    }

    /// Reads up to `attempts` times, `pause` apart, until one works, so a single failed read is not taken for a
    /// missing interface. The pause suspends; it holds no thread. A cancelled request stops retrying at once and says
    /// so, rather than make its attempts without pausing and conclude the interface is missing.
    func untilAnswered() async -> Outcome {
        for attempt in 1 ... Self.attempts {
            if let snapshot = await once() {
                return .answered(snapshot)
            }
            guard attempt < Self.attempts else { break }
            do {
                // Checked before pausing, so a cancelled request stops whatever the pause.
                try Task.checkCancellation()
                try await Task.sleep(for: pause)
            } catch {
                return .cancelled
            }
        }
        return .unanswered
    }
}
