// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

@Suite(.readsAccessibilityTree) @MainActor
struct UninstallViewTests {
    typealias Page = UninstallSamples.Page

    @MainActor
    private final class Presses {
        var log: [String] = []
    }

    private let presses = Presses()

    private func tab(_ sheet: Page? = nil) -> AdvancedSettingsView<String> {
        AdvancedSettingsView(
            UninstallSamples.row, sheet: sheet,
            ask: { presses.log.append("ask") }, press: { presses.log.append($0) }
        )
    }

    private func content(_ page: Page) -> UninstallContentView<String> {
        UninstallContentView(page) { presses.log.append($0) }
    }

    @Test(.timeLimit(.minutes(60)))
    func `the single row asks and the question arrives as a sheet only when given`() async {
        let tree = AccessibilityTree(tab(), size: CGSize(width: SettingsLayout.width, height: 800), getsSheets: true)
        let row = UninstallSamples.row
        #expect(tree.elements.map(\.words) == [
            "AXHeading | Uninstall", "AXStaticText | \(row.title) | \(row.caption)", "AXButton | \(row.button)",
        ])
        #expect(tree.button(row.button)?.press() == true)
        #expect(presses.log == ["ask"])
        #expect(tree.sheetsKeepingTheApp.isEmpty)
        tree.show(tab(UninstallSamples.question()))
        while tree.sheetsKeepingTheApp.isEmpty, !Task.isCancelled {
            tree.settle()
            await Task.yield()
        }
        #expect(tree.sheetsKeepingTheApp == [true])
        #expect(presses.log == ["ask"])
    }

    @Test(arguments: [true, false])
    func `only Cancel has keys and the choices say what follows even in demo mode`(demo: Bool) throws {
        let question = UninstallSamples.question(demo: demo)
        let tree = AccessibilityTree(content(question))
        #expect(!tree.tookFocus)
        #expect(presses.log.isEmpty)
        #expect(tree.takesShortcut("\r", code: 36))
        #expect(tree.takesShortcut("\u{1B}", code: 53))
        #expect(presses.log == ["Cancel", "Cancel"])
        presses.log = []
        for choice in question.buttons {
            let button = try #require(tree.button(choice.label))
            #expect(button.isEnabled == choice.enabled)
            #expect(button.help == choice.consequence)
            button.press()
        }
        #expect(presses.log == question.buttons.filter(\.enabled).map(\.action))
        let title = try #require(question.title)
        var expected = ["AXHeading | \(title)"]
        expected += question.lines.map { "AXStaticText | \($0)" }
        if let note = question.caption {
            expected.append("AXStaticText | \(note)")
        }
        for choice in question.buttons {
            let consequence = try #require(choice.consequence)
            expected.append("AXButton | \(choice.label)")
            expected.append("AXStaticText | \(consequence)")
        }
        #expect(tree.elements.map(\.words) == expected)
    }

    @Test func `letting a sheet go cancels the right step and a wait offers only Cancel`() {
        let progress = Page(
            title: "Canceling the update…", buttons: [.init("Cancel", action: "stop", style: .cancel)], dismiss: "stop"
        )
        tab(UninstallSamples.question()).presented.wrappedValue = false
        tab(progress).presented.wrappedValue = false
        #expect(presses.log == ["Cancel", "stop"])
        let tree = AccessibilityTree(content(progress))
        #expect(tree.elements.map(\.label) == ["Canceling the update…", "Cancel"])
        #expect(tree.takesShortcut("\r", code: 36))
        #expect(tree.takesShortcut("\u{1B}", code: 53))
        #expect(presses.log == ["Cancel", "stop", "stop", "stop"])
    }

    @Test func `the login notice asks before it opens anything and can be dismissed`() {
        let notice = Page(
            title: "Nothing was removed",
            lines: ["Sight couldn't turn off opening at login. Turn it off in System Settings, then try again."],
            buttons: [
                .init("Cancel", action: "cancel", style: .cancel),
                .init("Open Login Items", action: "open", style: .plain),
            ],
            dismiss: "close"
        )
        let tree = AccessibilityTree(content(notice))
        #expect(presses.log.isEmpty)
        #expect(tree.takesShortcut("\r", code: 36))
        #expect(tree.takesShortcut("\u{1B}", code: 53))
        #expect(tree.button("Open Login Items")?.press() == true)
        tab(notice).presented.wrappedValue = false
        #expect(presses.log == ["cancel", "cancel", "open", "close"])
        #expect(!tab(UninstallSamples.success).presented.wrappedValue)
    }

    @Test(arguments: [UninstallSamples.success, UninstallSamples.left])
    func `every path and button of the last window is read in order`(page: Page) throws {
        let tree = AccessibilityTree(content(page))
        let words = page.lines + page.paths + [page.caption].compactMap(\.self)
        let heading = try #require(page.title)
        #expect(tree.elements.map(\.words) == ["AXHeading | \(heading)"]
            + words.map { "AXStaticText | \($0)" }
            + page.buttons.map { "AXButton | \($0.label)" })
        for button in page.buttons {
            #expect(tree.button(button.label)?.press() == true)
        }
        #expect(presses.log == page.buttons.map(\.action))
    }

    /// The 800 × 400 display in SettingsRoomTests leaves 283 points below the menu bar and above the Dock.
    @Test(arguments: [UninstallSamples.question(shared: true), UninstallSamples.left])
    func `the smallest display scrolls the words and keeps every button in reach`(page: Page) throws {
        let room = CGSize(width: SettingsLayout.questionWidth, height: 400 - 37 - 80)
        let host = WindowCheck.Hosted(content(page), size: room)
        let buttons = try #require(host.rects["uninstall.buttons"])
        #expect(buttons.maxY <= room.height)
        #expect(buttons.minY > 0)
        for choice in page.buttons {
            let button = try #require(host.tree.button(choice.label))
            #expect(button.frame.minY >= buttons.minY && button.frame.maxY <= room.height)
        }
        let words = try #require(host.rects["uninstall.words"])
        #expect(words.minY >= 0 && words.maxY > buttons.minY)
        try #require(host.tree.scrollPage(toEnd: true))
        let end = try #require(host.rects["uninstall.words"])
        #expect(end.minY < words.minY && end.maxY <= buttons.minY)
        #expect(host.rects["uninstall.buttons"] == buttons)
        try #require(host.tree.scrollPage(toEnd: false))
        #expect(host.rects["uninstall.words"] == words)
    }

    @Test func `the longest question and notice fit and all the paths stand above the buttons`() throws {
        for page in [UninstallSamples.question(shared: true), UninstallSamples.left] {
            let rects = WindowCheck.rects(of: content(page))
            let whole = try #require(rects["uninstall"])
            #expect(whole.width == SettingsLayout.questionWidth)
            #expect(whole.height < SettingsLayout.tallestTab)
            let footer = try #require(rects["uninstall.buttons"])
            for index in page.paths.indices {
                let rect = try #require(rects["uninstall.path.\(index)"])
                #expect(rect.maxY < footer.minY)
                #expect(rect.maxX <= whole.width - SettingsLayout.sheetInset)
            }
        }
    }
}
