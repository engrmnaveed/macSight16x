// SPDX-License-Identifier: Apache-2.0

import Foundation

extension Duration {
    /// This duration rounded up to whole seconds. Zero for a duration that is not positive.
    var roundedUpToWholeSeconds: Duration {
        guard self > .zero else { return .zero }
        let (seconds, attoseconds) = components
        return .seconds(attoseconds > 0 ? seconds + 1 : seconds)
    }

    /// This duration in seconds, as Foundation counts time.
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
