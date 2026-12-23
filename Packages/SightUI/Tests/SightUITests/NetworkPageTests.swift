// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Network page around its card, and F4's states (views.md §15.5), drawn whole. The numbers are B9's (`.view`: 20
/// above, 24 at the sides, `gap: 16px`; the card's last line at least 28 high, `padding: 0 16px`, a hairline above) and
/// F4's (`.empty`: 32 around the words, 8 between them; the skeleton's header at 28 and its rows at 36).
@MainActor
struct NetworkPageTests {
    private func rects(
        _ page: NetworkPage?,
        size: CGSize = NetworkPreviewContent.first,
        showAll: (() -> Void)? = {}
    ) -> [String: CGRect] {
        WindowCheck.rects(of: NetworkPreviewContent.content(page, size: size, showAll: showAll))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: B9

    @Test func `the day's sentences stand over the card, sixteen apart`() throws {
        let rects = rects(NetworkSamples.day)
        expectRect(rects, "summary.sentence", left: 24, top: 20, height: 20)
        var top = try part(rects, "summary.sentence").maxY + 8
        for place in 0 ..< 4 {
            expectRect(rects, "note.\(place)", left: 24, top: top, height: 14)
            top += 16
        }
        #expect(rects["note.4"] == nil)
        expectRect(rects, "card", left: 24, top: top - 2 + 16, width: 924)
        #expect(rects["offline"] == nil && rects["closing"] == nil)
    }

    /// A day on which only browsers connected has no sentence, since no place of theirs is counted; what it leaves out
    /// and may have missed is said all the same.
    @Test func `what a day leaves out stands over the card where no sentence does`() {
        let notes = ["Sight doesn't keep where browsers connect, so those places aren't counted."]
        let ledger = NetworkLedger(rows: [NetworkSamples.browsersRow])
        let rects = rects(.list(NetworkList(notes: notes, ledger: ledger)))
        expectRect(rects, "note.0", left: 24, top: 20, height: 14)
        expectRect(rects, "card", left: 24, top: 20 + 14 + 16)
        #expect(rects["summary.sentence"] == nil && rects["note.1"] == nil && rects["row.0"] != nil)
    }

    /// The day's amounts move on, and so does what the page may say of now, so it asks for a newer page at least once a
    /// minute while it is given a way to (`SystemRefresh`, which its own test holds to its interval and its end).
    @Test func `the page asks for a newer one at least once a minute`() {
        #expect(NetworkPageView.refreshInterval <= .seconds(60))
        #expect(NetworkPageView.refreshInterval > .zero)
    }

    /// In the app the page scrolls, and a day opened to its two hundred places makes the rows in view and not all of
    /// them, which would hold the window for a third of a second.
    @Test func `in the app only the rows in view are made`() {
        let rows = (0 ..< 200).map { place in
            NetworkSamples.place(
                "\(place)", "host-\(place).example", users: NetworkSamples.users([.agent], "Zed"),
                data: NetworkSamples.notKnown
            )
        }
        let page = NetworkPageView(page: NetworkSamples.card(NetworkLedger(rows: rows)))
            .frame(width: 924, height: NetworkPreviewContent.first.height)
        let made = WindowCheck.rects(of: page).keys.count { $0.hasPrefix("row.") && $0.hasSuffix(".status") }
        #expect(made > 0 && made < 100, "\(made) rows of 200")
    }

    @Test func `the card's last line says how many do not show, with the button at its end`() throws {
        let rects = rects(NetworkSamples.day)
        let card = try part(rects, "card")
        let last = try part(rects, "row.\(NetworkSamples.rows.count - 1)")
        expectRect(rects, "fold", left: card.minX, top: last.maxY, width: card.width, height: 28)
        expectRect(rects, "fold.line", top: last.maxY, height: 1)
        expectRect(rects, "fold.words", left: card.minX + 16, height: 14)
        expectRect(rects, "fold.showAll", height: 28, right: card.maxX - 16)
        #expect(try abs(card.maxY - part(rects, "fold").maxY) <= 0.5, "the card ends with it")
    }

    /// With nothing to do there is no button, and the count stays: what does not show is never left unsaid.
    @Test func `without an action the count stands alone`() {
        let rects = rects(NetworkSamples.day, showAll: nil)
        #expect(rects["fold.words"] != nil && rects["fold.showAll"] == nil)
    }

    @Test func `a list that shows every place has no last line`() {
        let rects = rects(NetworkSamples.cardPage)
        for part in ["fold", "summary", "offline", "closing"] {
            #expect(rects[part] == nil, "\(part)")
        }
    }

    /// "All" is never said beside places the list does not hold: what is not listed stands in the same line.
    @Test func `what the day does not list stands under what does not show, line by line`() throws {
        let rects = rects(NetworkSamples.dayPastItsLimits)
        let fold = try part(rects, "fold")
        #expect(abs(fold.height - (4 * 14 + 3 * 2 + 2 * 4)) <= 0.5, "\(fold.height)")
        var top = fold.minY + 4
        for name in ["fold.words"] + (0 ..< 3).map({ "fold.notListed.\($0)" }) {
            expectRect(rects, name, left: fold.minX + 16, top: top, height: 14)
            top += 16
        }
        #expect(rects["fold.showAll"] == nil)
    }

    /// At the smallest window the sentences wrap, and the count keeps clear of the button.
    @Test func `at the smallest window nothing runs into anything or past the page`() throws {
        let size = CGSize(width: NetworkPreviewContent.minimum.width, height: 900)
        for page in [NetworkSamples.day, NetworkSamples.dayPastItsLimits, NetworkSamples.dayOffline] {
            let rects = rects(page, size: size)
            for (name, rect) in rects where !["content", "detail", "detail.line"].contains(name) {
                #expect(rect.minX >= 24 - 0.5 && rect.maxX <= size.width - 24 + 0.5, "\(name): \(rect)")
            }
            let (words, line) = try (part(rects, "fold.words"), part(rects, "fold"))
            #expect(words.maxX + 8 <= rects["fold.showAll"]?.minX ?? line.maxX, "the count and the button")
        }
    }

    // MARK: F4

    @Test func `offline is a banner over the rest, which stays as it is`() throws {
        let (online, offline) = (rects(NetworkSamples.day), rects(NetworkSamples.dayOffline))
        let banner = try part(offline, "offline")
        expectRect(offline, "offline", left: 24, top: 20, width: 924)
        let down = banner.height + 16
        for name in ["summary.sentence", "note.3", "card", "row.0", "fold"] {
            let before = try part(online, name)
            expectRect(offline, name, left: before.minX, top: before.minY + down, height: before.height)
        }
    }

    @Test func `very little is the list in its place, with its closing line`() throws {
        let rects = rects(NetworkSamples.little)
        let card = try part(rects, "card")
        expectRect(rects, "closing", left: 24, top: card.maxY + 16, height: 14)
        #expect(rects["row.0"] != nil && rects["row.1"] == nil && rects["fold"] == nil)
    }

    /// `.empty`: the words in the middle, and no card that could be taken for a day read whole with nothing in it.
    @Test func `an empty day is its words in the middle, with what may have been missed under them`() throws {
        for size in [NetworkPreviewContent.first, NetworkPreviewContent.minimum] {
            for words in [NetworkSamples.empty, NetworkSamples.emptyWithGaps] {
                let rects = rects(.empty(words), size: size)
                let (content, block) = try (part(rects, "content"), part(rects, "empty"))
                #expect(abs(block.midX - content.midX) <= 1 && abs(block.midY - content.midY) <= 1)
                #expect(try abs(part(rects, "empty.title").minY - (block.minY + 32)) <= 0.5)
                #expect((rects["empty.detail"] != nil) == (words.detail != nil))
                for place in words.notes.indices {
                    let note = try part(rects, "note.\(place)")
                    #expect(note.width <= 340.5 && abs(note.midX - content.midX) <= 1, "\(note)")
                }
                #expect(rects["note.\(words.notes.count)"] == nil && rects["card"] == nil)
            }
        }
    }

    @Test func `an empty day offline has the banner at the top`() throws {
        let words = NetworkEmpty(title: "Nothing yet.", detail: NetworkSamples.empty.detail, isOffline: true)
        let rects = rects(.empty(words))
        expectRect(rects, "offline", left: 24, top: 20, width: 924)
        #expect(try part(rects, "empty").minY > part(rects, "offline").maxY)
    }

    /// F4's blocks, one of each for each row.
    @Test func `the skeleton has a block of each kind for each of its rows`() {
        for widths in [
            NetworkLayout.skeletonCategoryWidths, NetworkLayout.skeletonServiceWidths,
            NetworkLayout.skeletonAmountWidths,
        ] {
            #expect(widths.count == NetworkLayout.skeletonRows)
        }
        #expect(NetworkLayout.skeletonRows == 6 && NetworkLayout.skeletonHeaderWidths == [56, 48])
        #expect(NetworkLayout.skeletonStatusWidth == 64 && NetworkLayout.stateTextWidth == 340)
    }

    /// The blocks stand where the cells will: in the same columns, and at the row's height.
    @Test func `loading is a header and six rows of blocks in the columns of the rows to come`() throws {
        for size in [NetworkPreviewContent.first, NetworkPreviewContent.minimum] {
            let (loading, list) = (rects(nil, size: size), rects(NetworkSamples.little, size: size))
            let card = try part(list, "card")
            expectRect(loading, "skeleton.sentence", left: 24, top: 23, width: 300, height: 14)
            expectRect(loading, "card", left: card.minX, top: card.minY, width: card.width, height: 28 + 6 * 36)
            for place in 0 ..< 6 {
                expectRect(loading, "skeleton.\(place)", top: card.minY + 28 + CGFloat(place) * 36, height: 36)
            }
            try expectRect(loading, "skeleton.0.data", right: part(list, "row.0.data").maxX)
            #expect(loading["row.0"] == nil && loading["summary"] == nil && loading["empty"] == nil)
        }
    }

    // MARK: Inks

    /// A sentence of a page, the ink it is in and the surface it is on.
    private struct Line {
        let page: NetworkPage
        let name: String
        let ink: ColorToken
        var surface = ColorToken.surface0
    }

    private static let lines = [
        Line(page: NetworkSamples.day, name: "summary.sentence", ink: .ink),
        Line(page: NetworkSamples.day, name: "note.1", ink: .ink2),
        Line(page: NetworkSamples.day, name: "fold.words", ink: .ink3, surface: .surface1),
        Line(page: NetworkSamples.day, name: "fold.showAll.word", ink: .ink2, surface: .surface1),
        Line(page: NetworkSamples.dayPastItsLimits, name: "fold.notListed.1", ink: .ink3, surface: .surface1),
        Line(page: NetworkSamples.little, name: "closing", ink: .ink3),
        Line(page: .empty(NetworkSamples.empty), name: "empty.title", ink: .ink),
        Line(page: .empty(NetworkSamples.empty), name: "empty.detail", ink: .ink2),
        Line(page: .empty(NetworkSamples.emptyWithGaps), name: "note.0", ink: .ink2),
    ]

    @Test(arguments: [ColorScheme.light, .dark])
    func `each sentence is in its ink`(scheme: ColorScheme) throws {
        for line in Self.lines {
            let view = NetworkPreviewContent.content(line.page)
            let rect = try part(WindowCheck.rects(of: view, scheme: scheme), line.name)
            let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
            let inked = mostInked(pixels, in: rect, background: rgba(line.surface, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(line.ink, scheme), line.name)
        }
    }
}
