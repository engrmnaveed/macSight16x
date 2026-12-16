// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The processor time this thread spends running `body`: what the work costs, not how long a busy machine kept it
/// waiting for a processor (M0-23). `body` runs to its end on the calling thread, so the thread's clock counts all of
/// its work and none of the tests running beside it.
func processorTime(_ body: () throws -> Void) rethrows -> Duration {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try body()
    return .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
}
