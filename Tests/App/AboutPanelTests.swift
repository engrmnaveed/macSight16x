// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

/// The system draws and reads the attributed credits. No test opens the panel.
@MainActor
struct AboutPanelTests {
    @Test func `only the demo gives the About panel a notice to show and read`() throws {
        let live = AboutPanel.options(bundle: .main, isDemo: false)
        let demo = AboutPanel.options(bundle: .main, isDemo: true)
        #expect(live[.credits] == nil)
        #expect(demo[.version] as? String == live[.version] as? String)
        let notice = try #require(demo[.credits] as? NSAttributedString)
        #expect(notice.string == "Demo mode: sample data and planned features")
    }
}
