// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// The menu bar item's menu and VoiceOver actions, word for word, with the product's name from its constant.
struct StatusItemTextTests {
    @Test func `the demo mode line is the copy guide's`() {
        #expect(StatusItemText.demoModeNotice == "Demo mode: sample data, not this Mac")
    }

    @Test func `quit names the product from its constant`() {
        #expect(StatusItemText.quit == "Quit \(SightProduct.name)")
        #expect(StatusItemText.quit.hasSuffix(SightProduct.name))
    }

    @Test func `the action that opens the menu says so`() {
        #expect(StatusItemText.showMenu == "Show menu")
    }
}
