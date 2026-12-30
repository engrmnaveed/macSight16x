// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation

/// Time for what the system does in the tests' process in the background.
///
/// That work and the tests off the main actor share one pool of threads, about one for each core. While those tests
/// keep every core busy it does not begin, for seconds on a machine with few cores, and a test on the main actor goes
/// on without it.
enum SpareTime {
    /// Waits until a piece of work of the lowest priority has had 10 ms of a core in that pool, so work that was asked
    /// for before it has had its turn. On a quiet Mac that is about as long; on a busy one it is as long as it takes.
    /// It goes on after two minutes at most, so that a test ends.
    static func wait() {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .background).async {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            while clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < 10_000_000 {}
            done.signal()
        }
        _ = done.wait(timeout: .now() + 120)
    }
}
