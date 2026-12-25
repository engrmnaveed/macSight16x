// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// The sheet with the apps treated as browsers (docs/engineering/views.md §20.7), as it is laid out, read and used.
@Suite(.readsAccessibilityTree) @MainActor
struct BrowserListViewTests {
    private typealias Samples = BrowserListSamples

    /// What the controls asked for, in order.
    @MainActor
    private final class Asked {
        var log: [String] = []
    }

    private let asked = Asked()

    private var actions: BrowserListActions {
        BrowserListActions(
            add: { [asked] in asked.log.append("add") },
            remove: { [asked] in asked.log.append("remove \($0)") },
            confirm: { [asked] in asked.log.append("yes") },
            cancel: { [asked] in asked.log.append("no") },
            closed: { [asked] in asked.log.append("closed") }
        )
    }

    /// The sheet with all of its list, since no test can read what scrolls (§5.4).
    private func tree(_ page: BrowserListPage) -> AccessibilityTree {
        AccessibilityTree(
            BrowserListView(page: page, isWhole: true, actions: actions) { [asked] in asked.log.append("done") },
            size: CGSize(width: 620, height: 1200)
        )
    }

    // MARK: What is read

    @Test func `each app is read with why it is there, before its button`() {
        let list = Samples.list
        #expect(tree(list).elements.map(\.words) == [
            "AXHeading | Apps Sight treats as browsers",
            "AXStaticText | \(list.caption)",
            "AXStaticText | “Safari” | On Sight's own list.",
            "AXStaticText | “Google Chrome” | On Sight's own list.",
            "AXStaticText | “Firefox” | On Sight's own list.",
            "AXStaticText | “Microsoft Edge” | On Sight's own list.",
            "AXStaticText | “Brave” | On Sight's own list.",
            "AXStaticText | “Arc” | On Sight's own list.",
            "AXStaticText | “Opera” | On Sight's own list.",
            "AXStaticText | Web pages inside other apps | Shown with macOS's own web engine. On Sight's own list.",
            "AXStaticText | “Meadow” | Your default browser. It stays on the list while it is."
                + " Sight is clearing what it was connected to.",
            "AXStaticText | “Harbor” | It was your default browser. Not found where it was.",
            "AXButton | Remove… | “Harbor”",
            // Two apps have one name, so each one's button says where its own is.
            "AXStaticText | “Orbit” | You added it. “/Applications/Orbit.app”",
            "AXButton | Remove… | “Orbit” “/Applications/Orbit.app”",
            // The place is spoken whole, however much of it is drawn.
            "AXStaticText | “Orbit” | You added it. Not cleared yet: the disk needs 1.2 GB free. Until then past"
                + " connections stay hidden. “\(Samples.longPlace)”",
            "AXButton | Remove… | “Orbit” “\(Samples.longPlace)”",
            "AXButton | Add an app…",
            "AXButton | Done",
        ])
    }

    @Test func `why an app was not added is read beside the button that was pressed`() {
        let words = tree(Samples.refused).elements.map(\.words)
        #expect(words.suffix(3) == [
            "AXButton | Add an app…",
            "AXStaticText | Sight knows Claude Code as an agent, so it can't be added."
                + " What agents are connected to is kept.",
            "AXButton | Done",
        ])
    }

    // MARK: What is pressed

    @Test func `each button asks for its own app, and only the button that adds asks for one`() {
        let tree = tree(Samples.list)
        let buttons = tree.buttons.filter { $0.label == "Remove…" }
        #expect(buttons.count == 3)
        for button in buttons {
            button.press()
        }
        #expect(tree.button("Add an app…")?.press() == true)
        #expect(tree.button("Done")?.press() == true)
        #expect(asked.log == ["remove 10", "remove 11", "remove 12", "add", "done"])
    }

    /// While an app is being chosen, and while the list is being changed. Done still closes the sheet.
    @Test func `while nothing can be changed no button but Done can be used`() {
        for page in [Samples.inDemoMode, Samples.page(Samples.all, canChange: false)] {
            for button in tree(page).buttons {
                #expect(button.isEnabled == (button.label == "Done"), "\(button.label)")
                button.press()
            }
        }
        #expect(asked.log == ["done", "done"])
        #expect(tree(Samples.inDemoMode).elements.map(\.words).contains(
            "AXStaticText | Demo mode doesn't change the list."
        ))
    }

    /// Escape goes one step back: from a question to the list, and from the list to the tab.
    @Test func `the list closes with Escape and not with Return, and a question goes back to the list`() {
        let list = tree(Samples.list)
        #expect(!list.takesShortcut("\r", code: 36))
        #expect(list.takesShortcut("\u{1B}", code: 53))
        #expect(asked.log == ["done"])
        for page in [Samples.adding, Samples.removing] {
            asked.log = []
            let question = tree(page)
            #expect(question.takesShortcut("\u{1B}", code: 53))
            #expect(question.takesShortcut("\r", code: 36))
            #expect(asked.log == ["no", "no"])
        }
    }

    @Test func `a question takes the place of the list and all its buttons`() {
        #expect(tree(Samples.adding).buttons.map(\.label) == ["Add", "Cancel"])
        #expect(tree(Samples.removing).buttons.map(\.label) == ["Remove", "Cancel"])
        #expect(tree(Samples.adding).elements.first?.words == "AXHeading | Treat Orbit as a browser?")
    }

    // MARK: The sheet

    /// The sheet comes as one that keeps the app from quitting, which the app's windows undo (`SightWindow`, §17.4).
    @Test(.timeLimit(.minutes(60)))
    func `the row's button opens the sheet, and asks the app nothing`() async {
        let tab = PrivacyAndDataView(
            PrivacyAndDataSamples.page,
            question: nil,
            browsers: Samples.list,
            heightLimit: .infinity,
            actions: PrivacyAndDataActions(
                deleting: PrivacyAndDataActions.Deleting(ask: {}, confirm: {}, cancel: {}), browsers: actions
            )
        )
        let tree = AccessibilityTree(tab, size: CGSize(width: 680, height: 1000), getsSheets: true)
        #expect(tree.sheetsKeepingTheApp.isEmpty)
        #expect(tree.button("Show the list…")?.press() == true)
        while tree.sheetsKeepingTheApp.isEmpty, !Task.isCancelled {
            tree.settle()
            await Task.yield()
        }
        #expect(tree.sheetsKeepingTheApp == [true])
        #expect(asked.log.isEmpty)
    }

    // MARK: How it is laid out

    @Test func `the sheet has one size, and what doesn't fit of the list scrolls`() throws {
        let room = CGSize(width: 800, height: 900)
        for page in [Samples.list, Samples.inDemoMode, Samples.refused] {
            let rects = WindowCheck.hostedRects(of: SettingsPreviewContent.browsers(page, isWhole: false), size: room)
            expectRect(rects, "browsers.heading", left: 20, top: 20, height: 20)
            expectRect(rects, "browsers.caption", left: 20, top: 44, height: 28)
            // The first row stands under the line under the words, and the buttons 20 from the sheet's end.
            expectRect(rects, "browser.1", left: 0, top: 93, height: 48)
            expectRect(rects, "browsers.done", height: 28, right: 600)
            let done = try #require(rects["browsers.done"])
            #expect(abs(done.midY - (rects["browsers.add"]?.midY ?? 0)) <= 0.5)
            #expect(done.maxY <= 460 && done.maxY >= 454, "the buttons are not at the sheet's end: \(done.maxY)")
        }
        let question = WindowCheck.hostedRects(
            of: SettingsPreviewContent.browsers(Samples.adding, isWhole: false), size: room
        )
        expectRect(question, "question", left: 0, top: 0, width: 620, height: 480)
        expectRect(question, "question.cancel", top: 432, height: 28, right: 600)
    }

    /// Where macOS shows scroll bars always, the bar takes its width from what scrolls. So this asks with that setting,
    /// made for a process of its own.
    @Test func `with scroll bars always shown no row moves, and no button is under the bar`() async {
        await #expect(processExitsWith: .success) {
            alarm(600)
            ScrollBars.always.set()
            try await Self.checkBesideABar()
        }
    }

    static func checkBesideABar() throws {
        let sheet = { (isWhole: Bool) in
            WindowCheck.hostedRects(
                of: SettingsPreviewContent.browsers(BrowserListSamples.list, isWhole: isWhole),
                size: CGSize(width: 620, height: 900)
            )
        }
        let rects = sheet(false)
        let room = try #require(rects["browsers.room"], "cannot tell: the window did not lay out what scrolls")
        try #require(room.width < 620 - 10, "cannot tell: no scroll bar took any width")
        for (name, rect) in sheet(true) where name.hasPrefix("browser.") {
            #expect(rects[name] == rect, "\(name) moved")
            #expect(!name.hasSuffix(".remove") || rect.maxX <= room.maxX, "\(name) is under the scroll bar")
        }
    }

    /// The long place is on one line and stays clear of the button; its two ends are left (§20.7).
    @Test func `a place that is too long keeps to its line`() throws {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.browsers(Samples.list))
        let short = try #require(rects["browser.11.place"])
        let long = try #require(rects["browser.12.place"])
        let button = try #require(rects["browser.12.remove"])
        #expect(short.height == 14 && long.height == 14)
        #expect(short.minX == 20 && long.minX == 20)
        #expect(long.maxX + 12 <= button.minX && long.width > 400)
        expectRect(rects, "browser.12.remove", height: 28, right: 600)
        #expect(rects["browser.1.place"] == nil && rects["browser.1.remove"] == nil)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `each text is its token`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.browsers(Samples.refused)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let texts: KeyValuePairs<String, ColorToken> = [
            "browsers.heading": .ink, "browsers.caption": .ink2, "browser.9.name": .ink, "browser.9.reason": .ink2,
            "browser.9.note": .ink, "browser.11.place": .ink2, "browsers.line": .ink,
        ]
        for (name, ink) in texts {
            let rect = try #require(rects[name], "\(name)")
            let inked = mostInked(pixels, in: rect, background: rgba(.surface1, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }
        let row = try #require(rects["browser.2"])
        expectFill(pixels, at: CGPoint(x: 100, y: row.minY), rgba(.line, scheme), "the line between two rows")
    }
}
