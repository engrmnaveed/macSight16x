// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension ActivityPage {
    /// The page while the day's connections cannot be shown: the words that the Network section has in two lines, in
    /// one, as F2's banner has them.
    init(_ notice: LedgerNotice) {
        self = .unavailable([notice.title.text, notice.detail?.text].compactMap(\.self).joined(separator: " "))
    }
}
