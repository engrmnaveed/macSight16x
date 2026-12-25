// SPDX-License-Identifier: Apache-2.0

@testable import SightUI

/// The window's state on the sample day seen in full, for the tests that are not about the day: it offers every depth
/// that is built. What a day of looks offers, as every live one is, is in `LiveDayDepthTests`. The product has no such
/// default: there, whoever makes a state says which day the window shows.
extension MainWindowState {
    convenience init(section: MainSection? = nil) {
        self.init(section: section, day: .seenInFull)
    }

    convenience init(section: MainSection?, sections: [MainSection]) {
        self.init(section: section, sections: sections, day: .seenInFull)
    }
}
