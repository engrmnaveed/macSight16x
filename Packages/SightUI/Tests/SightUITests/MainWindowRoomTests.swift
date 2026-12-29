// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// That every page stands in the room the window has for it (docs/engineering/views.md §7.5). Each is hosted inside
/// `MainWindowView`, as the app hosts it, in a window that is never shown.
///
/// The split view asks a page for the least room it can do with, and gives the whole of the window's content at least
/// what the page answers. With next to no width, a sentence that wraps and is never cut is a letter or a word a line,
/// and hundreds of points high. The content was then higher than the window and stood out of it at both ends: the
/// sidebar's rows and the top of the page above it, and a list that did not scroll, since it had the room it needed.
/// No check of a page by itself can see that, since each gives the page the room it is to have.
@Suite(.timeLimit(.minutes(60)))
@MainActor
struct MainWindowRoomTests {
    /// A section that joins the window has to join these pages.
    @Test func `every section of the window has a page here`() {
        #expect(Set(WindowPage.all.map(\.section)).isSuperset(of: MainSection.built))
    }

    @Test(arguments: WindowPage.all)
    func `a page has the window's height, from its top, and no more`(page: WindowPage) throws {
        let size = WindowLayout.minimumSize
        let area = try #require(WindowCheck.hostedRects(of: page.window, size: size)["detail"])
        #expect(abs(area.minX - SightSize.sizeSidebar) <= 1, "the sidebar has not the design's width beside it")
        #expect(area == CGRect(x: area.minX, y: 0, width: size.width - area.minX, height: size.height))
    }

    /// Not in the middle of its room, where a page with little on it would be without the area's alignment.
    @Test func `a page smaller than its room stands at the top left of it`() throws {
        let page = WindowPage(section: .system, name: "small") {
            Color.clear.frame(width: 100, height: 60).frameProbe("page")
        }
        let rects = WindowCheck.hostedRects(of: page.window, size: WindowLayout.minimumSize)
        let (area, small) = try (#require(rects["detail"]), #require(rects["page"]))
        #expect(small == CGRect(x: area.minX, y: 0, width: 100, height: 60))
    }

    /// What the split view asks before it lays anything out, at no width, and what it might ask at the page's own.
    @Test(arguments: WindowPage.all)
    func `a page asks the window for no height`(page: WindowPage) {
        for width in [0, WindowLayout.detailSize(window: WindowLayout.minimumSize).width] {
            let room = CGSize(width: width, height: 0)
            #expect(Self.size(of: page.area, in: room) == room)
        }
    }

    /// With a line open the day is longer than the smallest window, and with its hours open much longer than any.
    @Test(arguments: [
        (WindowPage.withAnOpenLine, ActivitySamples.looks, WindowLayout.minimumSize),
        (WindowPage.withEveryHourOpen, ActivitySamples.longDay, WindowLayout.minimumSize),
        (WindowPage.withEveryHourOpen, ActivitySamples.longDay, WindowLayout.firstSize),
    ])
    func `the list stands under the page's words, and scrolls to its last line and back`(
        page: WindowPage, day: ActivityTimeline, size: CGSize
    ) throws {
        let window = WindowCheck.Hosted(page.window, size: size)
        try Self.expectTheTop(of: window, size: size)
        let top = try #require(window.rects["group.0"]).minY
        #expect(try #require(window.rects["card"]).maxY > size.height, "the day is no longer than the window")

        try #require(window.tree.scrollPage(toEnd: true))
        let count = day.groups(.all, calendar: FixedRendering.formatter.calendar).map(\.entries.count).reduce(0, +)
        let last = try #require(window.rects["row.\(count - 1)"], "the last of \(count) lines is not drawn")
        #expect(last.minY > top && last.maxY < size.height)
        #expect(try #require(window.rects["card"]).maxY < size.height, "the list goes on under the window")
        let words = try #require(window.rects["covers"])
        #expect(words.minY > 0 && words.maxY < top, "the page's words moved")

        window.tree.scrollPage(toEnd: false)
        try Self.expectTheTop(of: window, size: size)
    }

    // MARK: Helpers

    /// The page's words, the first heading under them and the first line under that, all in the window.
    private static func expectTheTop(of window: WindowCheck.Hosted, size: CGSize) throws {
        let words = try #require(window.rects["covers"])
        let (heading, line) = try (#require(window.rects["group.0"]), #require(window.rects["row.0"]))
        #expect(words.minY > 0 && words.maxY < heading.minY)
        #expect(heading.maxY <= line.minY && line.maxY < size.height)
    }

    /// How large a view would be in a room, as what lays it out asks it.
    private static func size(of view: some View, in room: CGSize) -> CGSize? {
        let asked = Asked()
        _ = WindowCheck.rects(of: Asking(room: room, asked: asked) { view })
        return asked.answer
    }

    /// Asks the one view in it how large it would be in a room.
    private struct Asking: Layout {
        let room: CGSize
        let asked: Asked

        func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
            let answer = subviews.first?.sizeThatFits(ProposedViewSize(room))
            // An image is laid out where it is drawn, which is on the main actor.
            MainActor.assumeIsolated { asked.answer = answer }
            return CGSize(width: 10, height: 10)
        }

        func placeSubviews(in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) {}
    }

    @MainActor
    private final class Asked {
        var answer: CGSize?
    }
}
