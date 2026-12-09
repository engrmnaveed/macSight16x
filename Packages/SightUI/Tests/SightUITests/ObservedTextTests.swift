// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import Testing

/// Observed text on screen: what `SightCore` leaves of it, or the interface's own words when nothing is left.
struct ObservedTextTests {
    @Test func `a readable name is shown as SightCore leaves it`() {
        #expect(ObservedText.shown(ObservedString("Macintosh\u{200B} HD")) == "Macintosh HD")
    }

    @Test(arguments: ["", "\u{200B}", "\u{00A0}", "\u{3164}"])
    func `a name with nothing readable reads "No readable name"`(name: String) {
        #expect(ObservedText.shown(ObservedString(name)) == "No readable name")
    }
}
