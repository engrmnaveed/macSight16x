// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension Calendar {
    /// The hour of the clock a time falls in, in the calendar's time zone, from its first moment up to the next
    /// hour's. An hour the clock shows twice, in autumn, is two.
    ///
    /// The timeline's lines and the headers they stand under both ask this, so a line and its hour agree.
    func clockHour(holding date: Date) -> DateInterval {
        dateInterval(of: .hour, for: date) ?? DateInterval(start: date, duration: 0)
    }
}
