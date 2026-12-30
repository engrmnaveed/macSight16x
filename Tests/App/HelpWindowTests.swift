// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// The help window as the app makes it, with each of its pages whole (docs/engineering/views.md §21.3): what stands
/// under its title beside the list, how far a page scrolls, and the keys that close it and don't.
///
/// The window is never shown. What a person sees and reaches in it is theirs to look at.
@Suite(.timeLimit(.minutes(30)))
@MainActor
struct HelpWindowTests {
    private nonisolated static let sizes = [HelpLayout.firstSize, HelpLayout.minimumSize]

    /// A page that asked the window for room would push the list and its own top out of the window: the split view asks
    /// each for its least size at no width, where its sentences are a letter or a word a line.
    @Test(arguments: sizes)
    func `each page stands under the title and beside the list, from its top`(size: CGSize) throws {
        let shown = HelpWindowOfEveryPage(size: size)
        #expect(HelpWindowOfEveryPage.pages.pages.map(\.id) == HelpPage.Subject.allCases)
        for page in HelpPage.Subject.allCases {
            shown.show(page)
            let note = Comment(rawValue: page.title)
            let room = shown.underTheTitle
            #expect(room.minY > 0 && room.maxY == size.height, note)
            let area = try #require(shown.parts["detail"], note)
            #expect(abs(area.minX - HelpLayout.sidebarWidth) <= 1 && area.maxX == size.width, note)
            #expect(area.minY == room.minY && area.maxY == size.height, note)
            // All of the page is in the part that scrolls, which has all of the room.
            #expect(shown.parts["scrolls"] == area, note)
            let whole = try #require(shown.parts["page"], note)
            #expect(whole.minY == area.minY && whole.minX == area.minX, note)
            #expect(try #require(shown.parts["page.title"], note).minY > area.minY, note)
        }
    }

    /// As in the main window (`MainWindowTests`).
    @Test(arguments: sizes, SidebarOfAWindow.Way.allCases)
    func `nothing hides the list or moves the line at its side`(size: CGSize, way: SidebarOfAWindow.Way) throws {
        let shown = HelpWindowOfEveryPage(size: size)
        shown.show(.meter)
        try shown.ask(toHideTheListBy: way)
        #expect(try shown.sidebar.width == HelpLayout.sidebarWidth)
        let page = try #require(shown.parts["detail"])
        #expect(abs(page.minX - HelpLayout.sidebarWidth) <= 1 && page.maxX == size.width)
    }

    @Test func `the chosen page has Sight's fill alone behind it`() throws {
        let shown = HelpWindowOfEveryPage(size: HelpLayout.firstSize)
        for page in HelpPage.Subject.allCases {
            shown.show(page)
            #expect(try !shown.sidebar.systemDrawsASelection(), "\(page.title)")
        }
    }

    @Test(arguments: sizes)
    func `every page can be read to its last line, and the next one begins at its top`(size: CGSize) throws {
        let shown = HelpWindowOfEveryPage(size: size)
        for page in HelpPage.Subject.allCases {
            shown.show(page)
            let note = Comment(rawValue: page.title)
            let top = try #require(shown.parts["page"], note)
            #expect(top.minY == shown.underTheTitle.minY, note)
            #expect(top.maxY > size.height, "a page no longer than the window: \(page.title)")
            try shown.scrollToTheEnd()
            let end = try #require(shown.parts["page"], note)
            #expect(end.maxY == size.height && end.height == top.height, note)
        }
    }

    /// The sentences over the pages and under them are rows of the list, so none takes room from it.
    @Test(arguments: sizes)
    func `the list has a row for each page, between its two notes`(size: CGSize) throws {
        let shown = HelpWindowOfEveryPage(size: size)
        let area = try #require(shown.parts["detail"])
        let rows = try shown.listRows
        #expect(rows.count == HelpPage.Subject.allCases.count + 2)
        #expect(rows.first?.minY ?? 0 >= shown.underTheTitle.minY)
        #expect(rows.allSatisfy { $0.minX >= 0 && $0.maxX <= area.minX && $0.height > 0 })
        for (above, below) in zip(rows, rows.dropFirst()) {
            #expect(above.maxY <= below.minY)
        }
        // At the size it opens at, all of the list is in sight.
        #expect(size != HelpLayout.firstSize || rows.last?.maxY ?? .infinity <= size.height)
    }

    /// The system's list cuts what stands in a row to one line, and its rows are narrower where macOS always shows
    /// scroll bars and the list has to scroll. Whichever it is here, no word is cut in the rows as they are.
    @Test(arguments: sizes)
    func `nothing is cut in the list, with a scroll bar beside it too`(size: CGSize) throws {
        let shown = HelpWindowOfEveryPage(size: size)
        let content = HelpContent(HelpWindowOfEveryPage.pages)
        let row = try #require(shown.parts["introduction"]).width
        // The same rows in no list, as wide as they are in it.
        let whole = DrawnGlance.parts(of: VStack { HelpListRows(content: content, shown: .shows) }, width: row)
        for note in ["introduction", "credit"] {
            #expect(try #require(shown.parts[note]).height == whole[note]?.height, "\(note)")
        }
        for page in content.pages {
            let title = SidebarRow(title: page.article.title, isSelected: true)
            let needed = try #require(DrawnGlance.parts(of: title.fixedSize())["row.title"]).width
            let given = try #require(DrawnGlance.parts(of: title, width: row)["row.title"]).width
            #expect(given >= needed, "\(page.article.title)")
        }
        // The list's width has room for this much (`HelpWindowViewTests`).
        #expect(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) <= 17)
    }

    // MARK: - The keys

    /// SwiftUI's scroll view never has the keyboard, so the window takes the keys that nothing in it took.
    @Test func `the keys that scroll take the page to its ends and back, and no further`() throws {
        let shown = HelpWindowOfEveryPage(size: HelpLayout.firstSize)
        let (room, line) = (shown.underTheTitle, HelpLayout.lineHeight)
        let place = { try #require(shown.parts["page"]) }
        let whole = try place()
        #expect(whole.minY == room.minY && whole.height > 2 * room.height)
        for (goOn, goBack) in [
            (shown.pressing(.pageDown), shown.pressing(.pageUp)),
            (shown.pressing(.space), shown.pressing(.space, held: .shift)),
        ] {
            try goOn()
            // One line of what was in sight stays there.
            #expect(try place().minY == room.minY - (room.height - line))
            try goBack()
            #expect(try place() == whole)
            try goBack()
            #expect(try place() == whole, "past the first line")
        }
        try shown.press(.downArrow)
        #expect(try place().minY == room.minY - line)
        try shown.press(.upArrow)
        #expect(try place() == whole)

        try shown.press(.end)
        #expect(try place().maxY == room.maxY)
        try shown.press(.pageDown)
        #expect(try place().maxY == room.maxY, "past the last line")
        try shown.press(.home)
        #expect(try place() == whole)
    }

    /// The arrows are the list's own where it has the keyboard: they choose a page.
    @Test func `with the keyboard in the list the arrows choose a page, and Page Down scrolls it`() throws {
        let shown = HelpWindowOfEveryPage(size: HelpLayout.firstSize)
        try shown.giveTheListTheKeyboard()
        let first = HelpPage.Subject.allCases[0], second = HelpPage.Subject.allCases[1]
        #expect(shown.page == first)
        try shown.press(.downArrow)
        #expect(shown.page == second)
        #expect(try #require(shown.parts["page"]).minY == shown.underTheTitle.minY)
        try shown.press(.pageDown)
        #expect(shown.page == second)
        #expect(try #require(shown.parts["page"]).minY < shown.underTheTitle.minY)
        try shown.press(.upArrow)
        #expect(shown.page == first)
        #expect(try #require(shown.parts["page"]).minY == shown.underTheTitle.minY)
    }

    /// The list leaves Space to the window and takes Home and End: in a window as low as this one it has ends to go to.
    @Test func `with the keyboard in the list Space scrolls the page, and End and Home the list`() throws {
        let shown = HelpWindowOfEveryPage(size: HelpLayout.minimumSize)
        try shown.giveTheListTheKeyboard()
        let place = { try #require(shown.parts["page"]) }
        let (page, top, list) = try (shown.page, place(), shown.listRows)
        #expect(try #require(list.last).maxY > HelpLayout.minimumSize.height, "the list has no need to scroll")
        try shown.press(.space)
        let further = try place()
        #expect(further.minY < top.minY)
        #expect(try shown.listRows == list)

        try shown.press(.end)
        #expect(try #require(shown.listRows.last).maxY <= HelpLayout.minimumSize.height)
        #expect(try place() == further)
        try shown.press(.home)
        #expect(try shown.listRows == list)
        #expect(try place() == further)
        #expect(shown.page == page)
    }

    /// Command with an arrow, or Option with Page Down, is somebody else's.
    @Test(arguments: [NSEvent.ModifierFlags.command, .option, .control])
    func `a key that scrolls does not with another key held`(held: NSEvent.ModifierFlags) throws {
        let shown = HelpWindowOfEveryPage(size: HelpLayout.firstSize)
        let top = try #require(shown.parts["page"])
        for key in [PressedKey.pageDown, .space, .downArrow, .end] {
            let event = try key.event(held: held, in: shown.window)
            // Asked of the window alone: AppKit makes a sound for a key that nobody took.
            #expect(!shown.window.scrolls(by: event))
        }
        #expect(shown.parts["page"] == top)
    }

    // MARK: - The window

    @Test func `it is called Help, keeps no place and can't be made smaller than its text allows`() {
        let window = HelpWindowOfEveryPage(size: HelpLayout.firstSize).window
        #expect(window.title == "16x Sight Help")
        #expect(window.frameAutosaveName.isEmpty)
        #expect(!window.isRestorable)
        #expect(window.contentMinSize == HelpLayout.minimumSize)
        #expect(window.styleMask.isSuperset(of: [.titled, .closable, .resizable]))
        #expect(!window.isVisible)
    }

    /// Whatever stands between a page and the window could still take the key and close it, so it goes the whole way.
    @Test func `nothing closes on Escape, and Command-W closes it`() throws {
        let shown = HelpWindowOfEveryPage(size: HelpLayout.firstSize)
        let window = shown.window
        let closings = Closings(of: window)
        let content = try #require(window.contentView)
        let escape = try PressedKey.escape.event(held: [], in: window)
        for page in HelpPage.Subject.allCases {
            shown.show(page)
            // No button of a page is on the key.
            #expect(!window.performKeyEquivalent(with: escape), "\(page.title)")
            content.keyDown(with: escape)
            content.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil)
            window.sendEvent(escape)
        }
        #expect(closings.seen == 0)
        #expect(try window.performKeyEquivalent(with: PressedKey.letterW.event(held: .command, in: window)))
        #expect(closings.seen == 1)
    }

    /// Counts the closings of a window, as AppKit tells of them.
    @MainActor
    private final class Closings: NSObject {
        private(set) var seen = 0

        init(of window: NSWindow) {
            super.init()
            NotificationCenter.default.addObserver(
                self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window
            )
        }

        @objc private func willClose() {
            seen += 1
        }
    }
}
