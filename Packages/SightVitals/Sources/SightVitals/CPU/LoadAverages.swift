// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The number of threads running or waiting to run, averaged by the kernel over 1, 5 and 15 minutes
/// (`getloadavg(3)`). An average the call did not return is `.unknown(.notReported)`.
struct LoadAverages: Sendable, Codable, Hashable {
    /// Averaged over the last minute.
    var oneMinute: Observed<Double>
    /// Averaged over the last five minutes.
    var fiveMinutes: Observed<Double>
    /// Averaged over the last fifteen minutes.
    var fifteenMinutes: Observed<Double>
}
