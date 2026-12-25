// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The one limit of height that every tab of Settings has (docs/engineering/views.md §17.4): a tab that is lower
/// stands as it would with none, and a higher one stops there and scrolls. `PrivacyAndDataGeometryTests` asks more of
/// the highest tab.
@MainActor
struct SettingsTabLimitTests {
    /// Every tab, as the previews have it.
    private static func view(_ tab: SettingsTab) -> AnyView {
        switch tab {
        case .general: AnyView(SettingsPreviewContent.general())
        case .menuBar: AnyView(SettingsPreviewContent.menuBar())
        case .privacyAndData: AnyView(SettingsPreviewContent.privacy())
        }
    }

    /// Where the parts of a tab stand in a window, in a room that is higher than any, so that nothing but the limit
    /// holds it. What scrolls is narrower where this Mac shows scroll bars always, and that room is left out.
    private static func rects(_ tab: SettingsTab, atMost limit: CGFloat) -> [String: CGRect] {
        WindowCheck.hostedRects(
            of: view(tab).settingsTab(atMost: limit), size: CGSize(width: SettingsLayout.width, height: 1000)
        )
        .filter { $0.key != "room" }
    }

    /// 435 is what a display of 1024 × 640 leaves with the Dock at the bottom, and 515 without. General is higher than
    /// the first, and Menu bar is not: 300 is for that one.
    @Test(arguments: SettingsTab.allCases, [SettingsLayout.tallestTab, 515, 435, 300])
    func `a tab is as high as its page, up to the limit`(tab: SettingsTab, limit: CGFloat) throws {
        let whole = Self.rects(tab, atMost: .infinity)
        let page = try #require(whole["page"])
        #expect(whole["window"] == page)
        let limited = Self.rects(tab, atMost: limit)
        #expect(limited["window"] == CGRect(x: 0, y: 0, width: 680, height: min(page.height, limit)))
        // The page is in what scrolls, whole and where it was.
        #expect(Set(limited.keys) == Set(whole.keys))
        for (name, rect) in whole where name != "window" {
            #expect(limited[name] == rect, "\(name)")
        }
    }

    @Test func `the pages are as high as the documents say`() {
        #expect(SettingsTab.allCases.map { Self.rects($0, atMost: .infinity)["page"]?.height } == [460, 334, 734])
    }
}
