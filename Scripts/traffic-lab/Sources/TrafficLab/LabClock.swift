// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling
import SightSamplingLive

/// The one time of the lab: what has passed since the clock was made, on the continuous clock. The sampler's stream,
/// the pipeline and the lab's own notes are all on it, so what each says of one moment can be compared.
struct LabClock: SamplingClock {
    private let live = LiveSamplingClock()

    /// The wall clock when this clock was made. It is read once: a correction of it would part the lab's notes from the
    /// stream's.
    private let base = Date()

    /// The time now.
    var now: Duration {
        live.continuousTime()
    }

    /// The same as a date of the stream.
    var date: Date {
        base.addingTimeInterval(now / .seconds(1))
    }

    /// The lab's time of a date of the stream.
    func time(of date: Date) -> Duration {
        .seconds(date.timeIntervalSince(base))
    }

    func wallTime() -> Date {
        date
    }

    func continuousTime() -> Duration {
        now
    }

    func sleep(until deadline: Duration, tolerance: Duration) async throws {
        try await live.sleep(until: deadline, tolerance: tolerance)
    }

    /// Waits until a time.
    func sleep(until deadline: Duration) async throws {
        try await sleep(until: deadline, tolerance: .milliseconds(1))
    }
}
