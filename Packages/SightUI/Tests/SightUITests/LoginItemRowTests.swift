// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import Testing

/// The words of the row "Open 16x Sight at login" (E1), pinned one by one. Only the first caption is the frame's; the
/// others are proposals (docs/engineering/views.md §17.2).
struct LoginItemRowTests {
    @Test func `the row is named after the product`() {
        #expect(SettingsText.loginItem == "Open \(SightProduct.name) at login")
    }

    @Test func `each line has its words`() {
        let words: [LoginItemRow.Line: String] = [
            .caption: "It starts in the menu bar. No window opens.",
            .offInSystemSettings: "Off in System Settings, so Sight doesn't open at login.",
            .notAdded: "macOS didn't add Sight to the login items.",
            .notRemoved: "macOS didn't take Sight off the login items. Turn it off in System Settings.",
            .moveToApplications: "Move Sight to Applications first.",
            .demoMode: "Demo mode doesn't change this Mac's login items.",
        ]
        #expect(Set(words.keys) == Set(LoginItemRow.Line.allCases))
        for (line, text) in words {
            #expect(LoginItemRow(isOn: false, canChange: true, line: line).words == text)
        }
        #expect(SettingsText.openLoginItems == "Open Login Items")
    }

    /// The button leads to System Settings, so it stands only where something is to be done there.
    @Test func `the button stands beside the lines that send a person to System Settings`() {
        let lines = LoginItemRow.Line.allCases.filter {
            LoginItemRow(isOn: false, canChange: true, line: $0).offersLoginItems
        }
        #expect(lines == [.offInSystemSettings, .notAdded, .notRemoved])
    }
}
