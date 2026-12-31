// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// The tab for privacy and data laid out as E5 and the other tabs have it (docs/engineering/views.md §20.7): the page's
/// margins, 16 between sections, rows of 44 at the least with 8 and 16 around their words. And its height: its own, up
/// to a limit, past which it scrolls.
@MainActor
struct PrivacyAndDataGeometryTests {
    /// A card's sides: the window's width less 24 on each.
    private static let left: CGFloat = 24
    private static let right: CGFloat = 656

    /// The page's own height with nothing to say of the record, and seven apps on the list.
    private static let height: CGFloat = 734

    @Test(arguments: [ColorScheme.light, .dark])
    func `the sections stand under each other`(scheme: ColorScheme) {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.privacy(), scheme: scheme)
        // The times: a row is 8, 18, 14 for each line, and 8.
        expectRect(rects, "keeping.title", left: 28, top: 16, height: 14)
        expectRect(rects, "keeping.card", left: Self.left, top: 34, height: 234, right: Self.right)
        expectRect(rects, "keeping.note", left: 28, top: 272, height: 14)
        expectRect(rects, "data.title", left: 28, top: 302, height: 14)
        expectRect(rects, "data.card", left: Self.left, top: 320, height: 76, right: Self.right)
        expectRect(rects, "browsers.title", left: 28, top: 412, height: 14)
        expectRect(rects, "browsers.card", left: Self.left, top: 430, height: 62, right: Self.right)
        expectRect(rects, "leaves.title", left: 28, top: 508, height: 14)
        expectRect(rects, "leaves.card", left: Self.left, top: 526, height: 158, right: Self.right)
        expectRect(rects, "footer", left: 28, top: 700, height: 14)
        expectRect(rects, "window", left: 0, top: 0, width: 680, height: Self.height)
    }

    @Test func `each row's words start at its left inset and its button ends at its right one`() {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.privacy())
        for name in ["keeping.0", "keeping.3", "delete", "list", "leaves.0", "leaves.1", "leaves.ending"] {
            expectRect(rects, "\(name).name", left: 40, height: 18)
        }
        for name in ["delete", "list"] {
            expectRect(rects, "\(name).button", height: 28, right: 640)
            // The button stands in the middle of its row.
            #expect(rects["\(name).button"]?.midY == rects[name]?.midY)
        }
    }

    /// No line is cut: each takes as many whole lines as it needs, and keeps clear of the button.
    @Test(arguments: [
        PrivacyAndDataSamples.delete(), PrivacyAndDataSamples.deleting, PrivacyAndDataSamples.deletedNothing,
        PrivacyAndDataSamples.deletedWithCopiesLeft, PrivacyAndDataSamples.deletesNothingInDemoMode,
    ])
    func `what is said of the record stands whole under what the row deletes`(act: PrivacyAndDataPage.Act) throws {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.privacy(PrivacyAndDataSamples.page(act)))
        let caption = try #require(rects["delete.caption"])
        let button = try #require(rects["delete.button"])
        #expect(caption.maxX + 12 <= button.minX)
        #expect(caption.height == 42)
        #expect((rects["delete.status"] == nil) == (act.status == nil))
        if let status = rects["delete.status"] {
            #expect(status.minY == caption.maxY + 4)
            #expect(status.maxX + 12 <= button.minX)
            #expect(status.height >= 14 && status.height.truncatingRemainder(dividingBy: 14) == 0)
        }
    }

    @Test func `the reason the list cannot open stands below the button in the Browsers row`() throws {
        let page = PrivacyAndDataSamples.page(PrivacyAndDataSamples.deleting)
        let rects = WindowCheck.rects(of: SettingsPreviewContent.privacy(page))
        let line = try #require(rects["list.status"])
        let button = try #require(rects["list.button"])
        let row = try #require(rects["list"])
        #expect(line.minY >= button.maxY)
        #expect(row.contains(line))
        #expect(line.height == 14)
    }

    // MARK: The height

    /// A room that is higher than the page, so that nothing but the limit holds it.
    private static let room = CGSize(width: 680, height: 1000)

    /// Where the parts of the tab stand in a window. What scrolls has less room where this Mac shows scroll bars
    /// always, so that room is left out: what it changes is asked below, with the setting made for the test.
    private func tab(_ limit: CGFloat, size: DynamicTypeSize = .large) -> [String: CGRect] {
        WindowCheck.hostedRects(
            of: SettingsPreviewContent.privacy().settingsTab(atMost: limit).environment(\.dynamicTypeSize, size),
            size: Self.room
        )
        .filter { $0.key != "room" }
    }

    @Test func `with room for all of it the tab is as high as the page`() {
        let rects = tab(Self.height + 1)
        #expect(rects["window"]?.height == Self.height)
        #expect(rects["page"] == rects["window"])
    }

    /// Demo mode's row has a line of its own, and nothing leaves this Mac there: less than 700, so it scrolls only on a
    /// display with less room than that.
    @Test func `demo mode's page is lower`() {
        let page = PrivacyAndDataSamples.page(
            PrivacyAndDataSamples.deletesNothingInDemoMode, requests: PrivacyAndDataSamples.requestsInDemoMode
        )
        expectRect(WindowCheck.rects(of: SettingsPreviewContent.privacy(page)), "window", height: 638)
    }

    /// 700 is what the app gives on a display with room. The other two are what is left where macOS shows the largest
    /// text it offers for the display of a MacBook Air, 1024 × 640: 515 with no Dock at the bottom, and 435 with one.
    @Test(arguments: [SettingsLayout.tallestTab, 515, 435])
    func `past the limit the tab stops there, and all of the page is in what scrolls`(limit: CGFloat) {
        let rects = tab(limit)
        #expect(rects["window"] == CGRect(x: 0, y: 0, width: 680, height: limit))
        #expect(rects["page"] == CGRect(x: 0, y: 0, width: 680, height: Self.height))
        // Every part stands where it stands in the page as it is drawn whole, the last line with them.
        let whole = tab(.infinity)
        #expect(Set(rects.keys) == Set(whole.keys))
        for (name, rect) in whole where name != "window" {
            #expect(rects[name] == rect, "\(name)")
        }
        #expect((rects["footer"]?.maxY ?? 0) > limit)
    }

    /// The text of macOS's apps does not grow with a setting of the person's; what is drawn larger is the whole
    /// display, which the limit answers to.
    @Test func `the largest text size changes nothing`() {
        #expect(tab(SettingsLayout.tallestTab, size: .accessibility5) == tab(SettingsLayout.tallestTab))
    }

    /// macOS shows scroll bars always while a mouse is connected, or where the person asks for it, and the bar then
    /// takes its width from what scrolls. So this asks with that setting, made for a process of its own.
    @Test func `with scroll bars always shown nothing is narrower, and nothing is under the bar`() async {
        await #expect(processExitsWith: .success) {
            alarm(600)
            ScrollBars.always.set()
            try await Self.checkBesideABar()
        }
    }

    static func checkBesideABar() throws {
        let page = { (limit: CGFloat) in
            WindowCheck.hostedRects(of: SettingsPreviewContent.privacy().settingsTab(atMost: limit), size: room)
        }
        let rects = page(SettingsLayout.tallestTab)
        let beside = try #require(rects["room"], "cannot tell: the window did not lay out what scrolls")
        try #require(beside.width < 680 - 10, "cannot tell: no scroll bar took any width")
        for (name, rect) in page(.infinity) where !["window", "room"].contains(name) {
            #expect(rects[name] == rect, "\(name) moved")
        }
        #expect(right <= beside.maxX, "a card is under the scroll bar")
    }
}
