// SPDX-License-Identifier: Apache-2.0

import Testing

extension Trait where Self == TimeLimitTrait {
    /// The time limit of a suite whose tests wait for something to happen: it says that a test hangs, never how long
    /// one may take. A test's time counts from its start, also while it waits for a thread, and no test can take longer
    /// than the whole package, which took up to 221 seconds on GitHub. The limit is more than three times that.
    static var hangCeiling: Self {
        .timeLimit(.minutes(15))
    }
}
