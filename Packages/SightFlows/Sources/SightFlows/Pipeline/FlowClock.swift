// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One moment, on the pipeline's two clocks.
struct FlowMoment: Sendable, Hashable {
    /// The time since a fixed moment, on a clock that never goes back and counts through sleep. Every wait is counted
    /// on it.
    let elapsed: Duration

    /// The store's own time, which the stored times are in. It may move back at a start.
    let store: Date
}

/// The time the pipeline runs by. It reads no clock of its own: the app hands it the continuous clock and the store's
/// time, and a test one it moves by hand.
public struct FlowClock: Sendable {
    /// When Sight started, in the store's time. The pipeline is made later: the database is opened first, which can
    /// take minutes where its files are rebuilt.
    let appStarted: Date

    /// The time since a fixed moment, on a clock that never goes back.
    let elapsed: @Sendable () -> Duration

    /// The store's time.
    let storeTime: @Sendable () -> Date

    /// Waits until `elapsed` reaches a time. It throws when the waiting task is cancelled.
    let sleep: @Sendable (_ until: Duration) async throws -> Void

    /// Makes a clock from its three readings and the moment Sight started, in the store's time.
    public init(
        appStarted: Date,
        elapsed: @escaping @Sendable () -> Duration,
        storeTime: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (_ until: Duration) async throws -> Void
    ) {
        self.appStarted = appStarted
        self.elapsed = elapsed
        self.storeTime = storeTime
        self.sleep = sleep
    }

    /// Both readings, taken together.
    var moment: FlowMoment {
        FlowMoment(elapsed: elapsed(), store: storeTime())
    }
}
