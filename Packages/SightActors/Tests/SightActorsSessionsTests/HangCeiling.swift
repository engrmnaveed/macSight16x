// SPDX-License-Identifier: Apache-2.0

import Testing

extension Trait where Self == TimeLimitTrait {
    /// The time limit of a suite whose tests wait for something to happen: it says that a test hangs, never how long
    /// one may take. A test's time counts from its start, also while it waits for a thread, and on a machine with few
    /// cores it may wait for as long as the other tests run. This whole target took between 248 and 484 seconds in
    /// four builds on GitHub that passed, so the limit is nearly twice the longest. It still ends a hung test well
    /// before the build's own limit of 45 minutes, which would not name it.
    static var hangCeiling: Self {
        .timeLimit(.minutes(15))
    }
}
