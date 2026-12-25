// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension ActivityPage {
    /// The page while the day's connections cannot be shown: the words that the Network section has in two lines, in
    /// one, as F2's banner has them.
    init(_ notice: LedgerNotice) {
        self = .unavailable(notice.inOneLine)
    }
}

extension LedgerNotice {
    /// Its two lines in one, for a page that has one: Activity's, and the Now page's.
    var inOneLine: String {
        [title.text, detail?.text].compactMap(\.self).joined(separator: " ")
    }
}
