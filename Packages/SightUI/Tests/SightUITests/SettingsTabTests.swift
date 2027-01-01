// SPDX-License-Identifier: Apache-2.0

import SightUI
import Testing

/// The tabs of Settings: which there are, in their order, and how each is named (docs/engineering/views.md §17.4). That
/// macOS has their symbols is for the app's own tests, which make the tabs (`SettingsTabsTests`).
struct SettingsTabTests {
    @Test func `the tabs stand in their order, each with its name`() {
        #expect(SettingsTab.allCases.map(\.title) == ["General", "Menu bar", "Privacy and data"])
    }

    /// Live mode gets the tab once what it does can be done there (docs/engineering/views.md §20.7).
    @Test func `the tab for privacy and data is in both modes`() {
        #expect(SettingsTab.shown(isDemo: true) == [.general, .menuBar, .privacyAndData])
        #expect(SettingsTab.shown(isDemo: false) == [.general, .menuBar, .privacyAndData])
    }

    @Test func `each tab has a symbol of its own`() {
        #expect(SettingsTab.allCases.map(\.symbol) == ["gearshape", "menubar.rectangle", "hand.raised"])
    }
}
