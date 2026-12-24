// SPDX-License-Identifier: Apache-2.0

import Testing

extension Trait where Self == TimeLimitTrait {
    /// The time limit of a suite that puts many inputs to the code: past it, an input ran away. It is never how long
    /// a test may take. A test's time counts while the other tests have the processor too, and no test can take longer
    /// than the whole package, which took up to 427 seconds on GitHub. The limit is three times that.
    static var hangCeiling: Self {
        .timeLimit(.minutes(25))
    }
}
