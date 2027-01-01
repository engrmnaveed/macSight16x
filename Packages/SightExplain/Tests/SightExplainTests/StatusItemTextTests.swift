// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// The menu bar item's menu and VoiceOver actions, word for word, with the product's name from its constant.
struct StatusItemTextTests {
    @Test func `the demo mode line is the copy guide's`() {
        #expect(StatusItemText.demoModeNotice == "Demo mode: sample data and planned features")
    }

    @Test func `quit names the product from its constant`() {
        #expect(StatusItemText.quit == "Quit \(SightProduct.name)")
        #expect(StatusItemText.quit.hasSuffix(SightProduct.name))
    }

    /// The same words as Glance's footer button (A3, A5), with the product's name from its constant.
    @Test func `the item that opens the main window names the product`() {
        #expect(StatusItemText.openApp == "Open \(SightProduct.name)")
        #expect(StatusItemText.openApp.hasPrefix("Open "))
    }

    /// As across macOS, with the character for three points.
    @Test func `the item that opens the settings is the system's word`() {
        #expect(StatusItemText.openSettings == "Settings\u{2026}")
    }

    @Test func `the action that opens the menu says so`() {
        #expect(StatusItemText.showMenu == "Show menu")
    }
}
