// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightDemo
@testable import SightUI
import Testing

/// The main window as the app makes it, over the sample day as the sampling provider sees it, which is longer than the
/// window, and over the day seen in full, whose toolbar and depths differ (docs/engineering/views.md §5.5): what stands
/// under its title, beside its sections, and how far a page scrolls. `MainWindowRoomTests` in `SightUI` holds the same
/// of every page in each of its states, without the title.
///
/// The window is never shown. What a person sees and reaches in it is theirs to look at (views.md §7.8).
@Suite(.timeLimit(.minutes(30)))
@MainActor
struct MainWindowTests {
    private nonisolated static let sizes = [WindowLayout.firstSize, WindowLayout.minimumSize]

    /// Each section at 1×, and on a day seen in full, the one that offers it, Activity at 4× and at 1× again: the page
    /// must not stay as another one left it. On that day alone the toolbar has a depth dial in Activity (§7.9).
    @Test(arguments: sizes, [DemoObserver.sampler, .everything])
    func `each page stands under the title and beside the sidebar's rows`(
        size: CGSize, observer: DemoObserver
    ) async throws {
        let shown = WindowOnTheSampleDay(size: size, seenBy: observer)
        defer { shown.close() }
        let sections = shown.state.sections
        let deeper: [(section: MainSection, depth: Depth)] = [(.activity, .detail), (.activity, .glance)]
        for page in sections.map({ ($0, .glance) }) + (observer == .everything ? deeper : []) {
            await shown.show(page.section, at: page.depth)
            let note = Comment(rawValue: "\(page.section) at \(page.depth)")
            let room = shown.underTheTitle
            #expect(room.minY > 0 && room.maxY == size.height, note)
            // The page has the room under the title from the sidebar's edge on, and no more.
            let area = try #require(shown.parts["detail"], note)
            #expect(area == CGRect(
                x: area.minX, y: room.minY, width: size.width - area.minX, height: room.height
            ), note)
            let rows = try shown.sidebarRows
            #expect(rows.count == sections.count, note)
            #expect(rows.allSatisfy { room.contains($0) && $0.maxX <= area.minX && $0.height > 0 }, note)
        }
    }

    /// The split view gives a list whose width does not reach it one of its own, 144.
    @Test(arguments: sizes)
    func `the sidebar has the design's width beside every page`(size: CGSize) async throws {
        let shown = WindowOnTheSampleDay(size: size)
        defer { shown.close() }
        for section in shown.state.sections {
            await shown.show(section)
            #expect(try shown.sidebar.width == SightSize.sizeSidebar, "\(section)")
            // The page begins at the line between the two.
            #expect(try abs(#require(shown.parts["detail"]).minX - SightSize.sizeSidebar) <= 1, "\(section)")
        }
    }

    /// Nothing in the window would show the sidebar again. SwiftUI lets AppKit hide it again at each change of page, so
    /// there is one first.
    @Test(arguments: sizes, SidebarOfAWindow.Way.allCases)
    func `nothing hides the sidebar or moves the line at its side`(
        size: CGSize, way: SidebarOfAWindow.Way
    ) async throws {
        let shown = WindowOnTheSampleDay(size: size)
        defer { shown.close() }
        await shown.show(.agents)
        await shown.show(.system)
        try shown.ask(toHideTheSidebarBy: way)
        #expect(try shown.sidebar.width == SightSize.sizeSidebar)
        // The page has the rest: not the room under the sidebar, nor any past the window's edge.
        let page = try #require(shown.parts["detail"])
        #expect(abs(page.minX - SightSize.sizeSidebar) <= 1 && page.maxX == size.width)
    }

    /// The system's own is larger than Sight's fill and stood round it as a band in a window in front.
    @Test func `the selected section has Sight's fill alone behind it`() async throws {
        let shown = WindowOnTheSampleDay(size: WindowLayout.firstSize)
        defer { shown.close() }
        for section in shown.state.sections {
            await shown.show(section)
            #expect(try !shown.sidebar.systemDrawsASelection(), "\(section)")
        }
    }

    /// The tests above lay the window out after a change of page, which alone puts the setting back here.
    @Test func `the sidebar can't be hidden even for a moment after SwiftUI allows it`() async throws {
        let shown = WindowOnTheSampleDay(size: WindowLayout.firstSize)
        defer { shown.close() }
        await shown.show(.system)
        #expect(try !shown.sidebar.canBeHiddenOnceAllowed())
    }

    /// Neither window is one whose sidebar the app would call missing in the log.
    @Test func `a sidebar that is not found is told of, and those of the two windows are found`() throws {
        let shown = WindowOnTheSampleDay(size: WindowLayout.firstSize)
        defer { shown.close() }
        for window in [shown.window, HelpWindowOfEveryPage(size: HelpLayout.firstSize).window] {
            let keeper = SidebarKeeper()
            try keeper.tellOfAMiss(in: #require(window.contentView))
            #expect(!keeper.hasToldOfAMiss, "\(window.title)")
        }
        let keeper = SidebarKeeper()
        keeper.tellOfAMiss(in: NSView())
        #expect(keeper.hasToldOfAMiss)
    }

    @Test(arguments: sizes)
    func `a day in Activity stands under the title and scrolls to its last line and back`(size: CGSize) async throws {
        let shown = WindowOnTheSampleDay(size: size)
        defer { shown.close() }
        await shown.show(.activity)
        let top = try Self.expectTheTop(of: shown)
        #expect(try #require(shown.parts["card"]).maxY > size.height, "the day is no longer than the window")

        try shown.scroll(toEnd: true)
        let count = try shown.day.lines.count + shown.day.gaps.count
        let last = try #require(shown.parts["row.\(count - 1)"], "the last of \(count) lines is not drawn")
        #expect(last.minY > top && last.maxY < size.height)
        #expect(try #require(shown.parts["card"]).maxY < size.height, "the list goes on under the window")

        try shown.scroll(toEnd: false)
        #expect(try Self.expectTheTop(of: shown) == top)
    }

    /// SwiftUI sets the window's least size to nothing as it lays a page out.
    @Test func `the window is never smaller than its least size, whichever page it shows`() async {
        let shown = WindowOnTheSampleDay(size: WindowLayout.firstSize)
        defer { shown.close() }
        for section in shown.state.sections {
            await shown.show(section)
            #expect(shown.leastSize == WindowLayout.minimumSize, "\(section)")
            #expect(shown.size(whenGiven: CGSize(width: 400, height: 300)) == WindowLayout.minimumSize, "\(section)")
            #expect(shown.size(whenGiven: WindowLayout.firstSize) == WindowLayout.firstSize, "\(section)")
        }
    }

    /// Under the title, in this order: what the page says once of the day, whose processes it covers, the first heading
    /// and the first line. Gives where the list begins.
    private static func expectTheTop(of shown: WindowOnTheSampleDay) throws -> CGFloat {
        let parts = try ["note.0", "covers", "group.0", "row.0"].map { try #require(shown.parts[$0], "\($0)") }
        #expect(parts[0].minY > shown.underTheTitle.minY)
        for (above, below) in zip(parts, parts.dropFirst()) {
            #expect(above.maxY <= below.minY)
        }
        #expect(parts[3].maxY < shown.underTheTitle.maxY)
        return parts[2].minY
    }
}
