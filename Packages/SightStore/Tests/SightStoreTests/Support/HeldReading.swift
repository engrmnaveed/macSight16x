// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// Holds a made-up sampler in the middle of a pull until the test lets it go. What is held is a task and no thread:
/// all the tests share as many threads as the machine has cores, and a few held ones could keep each other waiting.
final class HeldReading: Sendable {
    private let isNext = Mutex(false)
    private let arrivals = AsyncStream<Void>.makeStream()
    private let release = AsyncStream<Void>.makeStream()

    /// The next metric that is read is held. It is done once.
    func holdNext() {
        isNext.withLock { $0 = true }
    }

    /// Passes, or waits to be let go of.
    func pass() async {
        let isHeld = isNext.withLock { isNext in
            defer { isNext = false }
            return isNext
        }
        guard isHeld else { return }
        arrivals.continuation.finish()
        for await _ in release.stream {}
    }

    /// Waits until a reading is held.
    func arrival() async {
        for await _ in arrivals.stream {}
    }

    func letGo() {
        release.continuation.finish()
    }
}
