// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the Now page writes to the log. It stands apart from everything that knows when the person last looked, which
/// may log nothing (`NowLookSourceTests`).
enum NowLog {
    /// A read of the day did not answer in time.
    static func readDropped() {
        SightLog(.presentation).error("The Now page: a read did not answer in time and was dropped")
    }
}
