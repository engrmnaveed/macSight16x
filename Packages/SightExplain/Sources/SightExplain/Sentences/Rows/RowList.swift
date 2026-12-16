// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The first of several names in a 4× cell, and how many others there were (a proposal): "api.github.com",
/// "api.github.com and 2 more", or "api.github.com and at least 3 more" where some were counted but not named. The
/// count goes through the formatter.
enum RowList {
    /// The first name as a template placed it, with the others counted after it. `others` is how many other names were
    /// named; `someOnlyCounted` says that connections went to others that were counted and not named, so there is at
    /// least one more.
    static func text(_ first: String, others: Int, someOnlyCounted: Bool, formatter: SightFormatter) -> String {
        if someOnlyCounted {
            return RowKey.andAtLeastMore.text(first, formatter.count(others + 1))
        }
        return others > 0 ? RowKey.andMore.text(first, formatter.count(others)) : first
    }
}
