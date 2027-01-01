// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightUI
import Testing

/// The tabs of the Settings window as the app makes it (docs/engineering/views.md §17.4): which there are in demo mode
/// and in live mode, and what each does to the window. The window is made and never shown.
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct SettingsTabsTests {
    @Test(arguments: [true, false])
    func `both modes have Privacy and data`(isDemo: Bool) throws {
        let window = SettingsMadeForTests.controller(withDemoTabs: isDemo).makeWindow()
        let tabs = try SettingsMadeForTests.tabs(of: window)
        let shown = SettingsTab.shown(isDemo: isDemo)
        #expect(shown.count == 3)
        #expect(tabs.tabViewItems.map(\.label) == shown.map(\.title))
        // A name that macOS does not have as a symbol would leave the tab with none.
        #expect(tabs.tabViewItems.allSatisfy { $0.image != nil })
        #expect(tabs.selectedTabViewItemIndex == 0)
        #expect(window.title == "General")
        #expect(window.subtitle == (isDemo ? StatusItemText.demoModeNotice : ""))
    }

    @Test func `the window has the name of the tab that is open`() throws {
        let window = SettingsMadeForTests.controller(withDemoTabs: true).makeWindow()
        let tabs = try SettingsMadeForTests.tabs(of: window)
        for index in [2, 1, 0] {
            tabs.selectedTabViewItemIndex = index
            #expect(window.title == SettingsTab.allCases[index].title)
        }
    }
}
