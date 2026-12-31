// SPDX-License-Identifier: Apache-2.0

import Testing

extension Trait where Self == TimeLimitTrait {
    /// The time limit of a suite whose tests wait for something to happen: it says that a test hangs, never how long
    /// one may take. A test's time counts from its start, also while it waits for a thread, and on a machine with few
    /// cores it may wait for as long as the other tests run. On 31 December 2026 this target took about 1,487 seconds
    /// on GitHub. Three times that, rounded up to 75 minutes, gives a test that can still respond to cancellation
    /// a chance to name itself before the package's 80-minute limit ends the run.
    static var hangCeiling: Self {
        .timeLimit(.minutes(75))
    }
}
