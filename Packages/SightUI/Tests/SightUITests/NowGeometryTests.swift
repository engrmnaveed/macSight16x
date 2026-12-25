// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Now page laid out against the numbers of B1 (docs/engineering/views.md §16.4), in the content area of the first
/// window, 972 × 708, and of the smallest, 752 × 548.
///
/// From the frame: 20 above and below and 24 at the sides, and 24 between the status, the columns and the vitals. The
/// status is 4 lower, 34 and 18 high with 4 between. A heading is 14 high, 8 above what it heads. A row is 78: 12 above
/// and below, lines of 18, 18 and 14 with 2 between, its tile of 36 at 16 and its words at 64. A line is 36: a mark of
/// 20 with 8 above and below. The agents' card is 320 wide, the frame's 548 without the sketch and its gap.
@MainActor
struct NowGeometryTests {
    /// Where what is under the status starts, with the second line and without it.
    static let region: CGFloat = 104
    static let regionAlone: CGFloat = 82

    /// The card's top, under its heading.
    static let card = region + 22

    private static func shot(_ name: String) throws -> NowPreviewContent.Shot {
        try #require(NowPreviewContent.shots["now-\(name)"], "no preview is named \(name)")
    }

    private static func rects(_ name: String, scheme: ColorScheme = .light) throws -> [String: CGRect] {
        try WindowCheck.rects(of: NowPreviewContent.content(shot(name)), scheme: scheme)
    }

    // MARK: B1

    @Test(arguments: [ColorScheme.light, .dark])
    func `the status, the two columns and the vitals stand where B1 has them`(scheme: ColorScheme) throws {
        let rects = try Self.rects("b1", scheme: scheme)
        expectRect(rects, "status.sentence", left: 24, top: 24, height: 34)
        expectRect(rects, "status.detail", left: 24, top: 62, height: 18)
        expectRect(rects, "region", left: 24, width: 924)
        expectRect(rects, "actors.heading", left: 24, top: Self.region, height: 14)
        expectRect(rects, "card", left: 24, top: Self.card, width: 320, height: 3 * 78 + 2)
        expectRect(rects, "lines.heading", left: 368, top: Self.region, height: 14)
        expectRect(rects, "lines", left: 368, top: Self.region, width: 580)
        expectRect(rects, "vitals.line", left: 24, top: 708 - 20 - 59, width: 924, height: 1)
        expectRect(rects, "vitals", left: 24, width: 924, height: 59)
        #expect(rects["notice"] == nil && rects["more"] == nil)
    }

    @Test func `an agent's row is the frame's, without the sketch`() throws {
        let rects = try Self.rects("b1")
        for place in 0 ..< 3 {
            let top = Self.card + 79 * CGFloat(place)
            expectRect(rects, "row.\(place)", left: 24, top: top, width: 320, height: 78)
            expectRect(rects, "row.\(place).tile", left: 40, top: top + 21, width: 36, height: 36)
            expectRect(rects, "row.\(place).words", left: 88, top: top + 12, width: 240, height: 54)
            expectRect(rects, "row.\(place).name", left: 88, top: top + 12, height: 18)
            expectRect(rects, "row.\(place).sentence", left: 88, top: top + 32, height: 18)
            expectRect(rects, "row.\(place).places", left: 88, top: top + 52, height: 14)
            let (name, length) = try (#require(rects["row.\(place).name"]), #require(rects["row.\(place).length"]))
            let beside = rects["row.\(place).project"] ?? length
            #expect(abs(beside.minX - name.maxX - 8) <= 0.5 && length.maxX <= 328.5 && length.height == 14)
        }
        for place in 1 ..< 3 {
            expectRect(rects, "row.\(place).line", left: 24, top: Self.card + 79 * CGFloat(place) - 1, width: 320)
        }
    }

    @Test func `the five lines stand under hairlines, level with the card`() throws {
        let rects = try Self.rects("b1")
        for place in 0 ..< 5 {
            let top = Self.card + 37 * CGFloat(place)
            expectRect(rects, "entry.\(place).line", left: 368, top: top, width: 580, height: 1)
            expectRect(rects, "entry.\(place)", left: 368, top: top + 1, width: 580, height: 36)
            expectRect(rects, "entry.\(place).mark", left: 368, top: top + 9, width: 20, height: 20)
            expectRect(rects, "entry.\(place).sentence", left: 396, top: top + 9, height: 18)
            expectRect(rects, "entry.\(place).time", top: top + 9, right: 948)
        }
        expectRect(rects, "lines.end", left: 368, top: Self.card + 5 * 37, width: 580, height: 1)
        expectRect(rects, "lines.link", top: Self.region, height: 14, right: 948)
    }

    @Test(arguments: [("b1", CGSize(width: 972, height: 708)), ("b1-minimum", CGSize(width: 752, height: 548))])
    func `the vitals share the width in equal columns at the bottom`(name: String, size: CGSize) throws {
        let rects = try Self.rects(name)
        let (column, height) = ((size.width - 48) / 4, size.height)
        let top = height - 20 - 46
        for place in 0 ..< 4 {
            let left = 24 + column * CGFloat(place)
            expectRect(rects, "tile.\(place)", left: left, top: top, width: column, height: 46)
            expectRect(rects, "tile.\(place).label", left: left + (place == 0 ? 0 : 17))
            expectRect(
                rects, "tile.\(place).sparkline", top: height - 20 - 5 - 16, width: 64, height: 16,
                right: left + column - (place == 3 ? 0 : 16)
            )
        }
        for place in [0, 1, 3] {
            expectRect(rects, "tile.\(place).value", top: height - 20 - 26, height: 26)
        }
        expectRect(rects, "tile.2.received", top: height - 20 - 32, height: 16)
        expectRect(rects, "tile.2.sent", top: height - 20 - 16, height: 16)
    }

    // MARK: The smallest window

    /// The card keeps its width and the lines still have more than the frame's 352, so the columns never stack.
    @Test func `in the smallest window the columns stand side by side`() throws {
        let rects = try Self.rects("b1-minimum")
        expectRect(rects, "card", left: 24, top: Self.card, width: 320)
        expectRect(rects, "lines", left: 368, top: Self.region, width: 360)
        expectRect(rects, "vitals", left: 24, width: 704)
        expectRect(rects, "entry.0.time", right: 728)
    }

    /// What does not fit on one line there takes as many as it needs, and the lines under it move down.
    @Test func `a sentence that does not fit wraps beside its lead's glyph`() throws {
        let rects = try Self.rects("first-look-minimum")
        expectRect(rects, "entry.0.sentence", height: 54)
        expectRect(rects, "entry.0", height: 70)
        let (lead, sentence) = try (#require(rects["entry.0.lead"]), #require(rects["entry.0.sentence"]))
        #expect(lead.minX >= 395.5 && lead.maxX <= sentence.minX)
        #expect(lead.midY < sentence.midY)
        expectRect(rects, "entry.1.line", top: Self.card + 71)
    }

    /// How tall each state is at the smallest window's width, with 24 above the vitals: all but one fit in its 548, and
    /// that one scrolls.
    @Test func `every state but the longest fits in the smallest window`() throws {
        for (name, shot) in NowPreviewContent.shots {
            var narrow = shot
            narrow.size = NowPreviewContent.minimum
            let height = try #require(WindowCheck.rects(of: NowPreviewContent.whole(narrow))["content"]).height
            #expect((height <= NowPreviewContent.minimum.height) == !name.hasPrefix("now-much"), "\(name) is \(height)")
        }
    }

    // MARK: One column

    @Test func `a column with nothing to show leaves the whole width to the other`() throws {
        let noAgents = try Self.rects("no-agents")
        expectRect(noAgents, "lines", left: 24, top: Self.regionAlone, width: 924)
        #expect(noAgents["actors"] == nil)
        let noLines = try Self.rects("no-lines")
        expectRect(noLines, "card", left: 24, top: Self.card, width: 924, height: 78)
        #expect(noLines["lines"] == nil && noLines["lines.link"] == nil)
    }

    @Test func `with nothing to show there is nothing between the status and the vitals`() {
        let nothing = NowDay(actors: NowPageTests.list([]))
        let page = NowPage(status: NowSamples.unavailable.status, content: .listed(nothing))
        let rects = WindowCheck.rects(of: NowPreviewContent.content(NowPreviewContent.Shot(page: page)))
        #expect(rects["region"] == nil)
        expectRect(rects, "vitals", top: 708 - 20 - 59)
        let whole = WindowCheck.rects(of: NowPreviewContent.whole(NowPreviewContent.Shot(page: page)))
        expectRect(whole, "content", height: 20 + 38 + 24 + 59 + 20)
    }

    @Test func `with no vital there is no row for them`() {
        let shot = NowPreviewContent.Shot(page: NowSamples.calm, tiles: [])
        #expect(WindowCheck.rects(of: NowPreviewContent.content(shot))["vitals"] == nil)
    }

    // MARK: The states

    /// Loading takes the room of four rows and five lines, so nothing moves by much as they arrive.
    @Test func `the skeletons take the places of what they stand for`() throws {
        let rects = try Self.rects("loading")
        expectRect(rects, "skeleton.status", left: 24, top: 24, width: 180, height: 34)
        expectRect(rects, "skeleton.detail", left: 24, top: 62, width: 260, height: 18)
        expectRect(rects, "actors.heading", left: 24, top: Self.region, height: 14)
        for place in 0 ..< 4 {
            expectRect(
                rects, "skeleton.\(place)", left: 24, top: Self.card + 79 * CGFloat(place), width: 320, height: 78
            )
        }
        for place in 0 ..< 5 {
            let top = Self.card + 37 * CGFloat(place) + 1
            expectRect(rects, "skeleton.entry.\(place)", left: 368, top: top, width: 580, height: 36)
        }
        expectRect(rects, "vitals", top: 708 - 20 - 59)
        #expect(rects["status.sentence"] == nil && rects["lines.link"] == nil)
    }

    @Test func `a day with nothing to list has its sentence in one card over the whole width`() throws {
        let empty = try Self.rects("empty")
        expectRect(empty, "card", left: 24, top: Self.regionAlone, width: 924, height: 66)
        let words = try #require(empty["empty.words"])
        #expect(abs(words.midX - 486) <= 0.5 && words.height == 18)
        let unavailable = try Self.rects("unavailable")
        expectRect(unavailable, "card", left: 24, top: Self.regionAlone, width: 924, height: 50)
        #expect(empty["lines"] == nil && unavailable["lines"] == nil)
    }

    @Test func `the line for the rest stands under the fourth row, at the rows' edges`() throws {
        let rects = try Self.rects("much")
        expectRect(rects, "more", left: 24, top: Self.card + 4 * 79, width: 320, height: 36)
        expectRect(rects, "more.words", left: 40, height: 18)
        expectRect(rects, "more.button", width: 28, height: 28, right: 328)
    }

    @Test func `why less may be shown stands under both columns`() throws {
        let rects = try Self.rects("behind")
        let (card, lines) = try (#require(rects["card"]), #require(rects["lines"]))
        let notice = try #require(rects["notice"])
        #expect(abs(notice.minY - max(card.maxY, lines.maxY) - 12) <= 0.5)
        #expect(notice.minX >= 24 && notice.width > 580)
    }

    /// Where nothing would happen there is no control.
    @Test func `with nothing to do there is no link and no button`() {
        let shot = NowPreviewContent.Shot(page: NowSamples.veryMuch)
        let rects = WindowCheck.rects(of: NowPreviewContent.content(shot, actions: NowActions()))
        #expect(rects["lines.link"] == nil && rects["more.button"] == nil)
        #expect(rects["lines.heading"] != nil && rects["more.words"] != nil)
    }

    // MARK: The widest figures

    /// The widest rates that the formatter gives, in the smallest window: the line gives way and no figure is cut.
    @Test func `no figure of a vital is cut`() throws {
        let fastest = { (bytes: Double) in
            VitalMetric(
                unit: .bytesPerSecond,
                availability: .available,
                series: VitalSeries(
                    readInterval: 1,
                    points: [VitalPoint(time: GlanceSamples.now, reading: .known(bytes))]
                )
            )
        }
        let network = GlanceVitalsTile(
            kind: .network, content: .receivedAndSent(received: fastest(999_000_000), sent: fastest(999_000))
        )
        let tiles = [GlanceSamples.tiles[0], GlanceSamples.tiles[1], network, GlanceSamples.tiles[3]]
        let shot = NowPreviewContent.Shot(page: NowSamples.calm, size: NowPreviewContent.minimum, tiles: tiles)
        let rects = WindowCheck.rects(of: NowPreviewContent.content(shot))
        let readouts = network.readouts(in: NowPreviewContent.window, formatter: FixedRendering.formatter)
        let parts = [("received", VitalRateLine.Direction.received), ("sent", .sent)]
        for ((part, direction), readout) in zip(parts, readouts) {
            let whole = VitalRateLine(direction: direction, readout: readout).fixedSize().frameProbe("whole")
            let width = try #require(WindowCheck.rects(of: whole)["whole"]).width
            #expect(try #require(rects["tile.2.\(part)"]).width >= width - 0.5, "\(part)")
        }
        #expect(try #require(rects["tile.2.sparkline"]).width > 40)
    }
}
