// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling
import SightSamplingLive
import Synchronization

/// When one look read: every process and every socket of the lab's was read between these two times.
struct Look: Sendable, Hashable {
    let start: Duration
    let end: Duration
}

/// The queue the sampler's looks read on, as in the app, which notes when each look read. It can hold a look up, as a
/// Mac that is too busy does.
final class LabReads: SamplingReadQueue {
    private let queue = SerialReadQueue()
    private let clock: LabClock
    private let state = Mutex((looks: [Look](), hold: Duration.zero))

    init(clock: LabClock) {
        self.clock = clock
    }

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await queue.perform { [self] in
            let hold = state.withLock { state in
                defer { state.hold = .zero }
                return state.hold
            }
            if hold > .zero {
                Thread.sleep(forTimeInterval: hold / .seconds(1))
            }
            let start = clock.now
            let value = work()
            let end = clock.now
            state.withLock { $0.looks.append(Look(start: start, end: end)) }
            return value
        }
    }

    /// Holds the next look for a time before it reads.
    func holdNextLook(for time: Duration) {
        state.withLock { $0.hold = time }
    }

    /// The looks that ended since this was last asked, in their order.
    func takeLooks() -> [Look] {
        state.withLock { state in
            defer { state.looks = [] }
            return state.looks
        }
    }
}
