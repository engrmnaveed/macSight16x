// SPDX-License-Identifier: Apache-2.0

import Foundation

extension Duration {
    /// This duration rounded up to whole seconds. Zero for a duration that is not positive, and never more than
    /// `Int64.max` seconds, so it cannot trap whatever the duration.
    var roundedUpToWholeSeconds: Duration {
        guard self > .zero else { return .zero }
        guard self < .seconds(Int64.max) else { return .seconds(Int64.max) }
        let (seconds, attoseconds) = components
        return .seconds(attoseconds > 0 ? seconds + 1 : seconds)
    }

    /// This duration in seconds, as Foundation counts time.
    var timeInterval: TimeInterval {
        self / .seconds(1)
    }
}
