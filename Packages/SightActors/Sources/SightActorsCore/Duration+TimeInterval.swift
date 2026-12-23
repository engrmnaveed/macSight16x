// SPDX-License-Identifier: Apache-2.0

import Foundation

extension Duration {
    /// The duration in seconds, as a time interval.
    var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
