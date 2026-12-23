// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The ledger in a narrow window (views.md §15.3; a proposal for the owner's look, following the Activity table's
/// rule, §13.10): B9 is drawn at one width, and at the smallest window (960, a card of 704) its columns do not fit with
/// the Service column left 32. First seen leaves, in the header and every row, exactly when the Service column would
/// fall under its floor; the words stay in each row's VoiceOver reading. Data today is as wide as "At least 999 MB
/// sent" needs (112) and Status 108, so the Service column is 148 at the smallest window, and what does not fit it
/// wraps.
extension NetworkGeometryTests {
    /// The narrowest row that shows First seen is 840: 16 + 8 in the padding, the six other columns (584) and the
    /// Service column at 160, and six gaps of 12.
    @Test func `in a narrow row First seen leaves, and the Service column keeps its floor`() {
        let threshold: CGFloat = 16 + 8 + 148 + 76 + 112 + 112 + 108 + 28 + 160 + 6 * 12
        #expect(threshold == 840)
        #expect(NetworkLayout.firstSeenRowWidth == threshold)
        #expect(NetworkLayout.showsFirstSeen(width: threshold))
        #expect(!NetworkLayout.showsFirstSeen(width: threshold - 0.5))
        let smallest = WindowLayout.detailSize(window: WindowLayout.minimumSize).width - 48
        #expect(smallest == 704)
        for width in stride(from: smallest, through: 1400, by: 4) {
            let widths = NetworkLayout.columns(width: width)
            let shows = NetworkLayout.showsFirstSeen(width: width)
            #expect(widths.count == (shows ? 7 : 6), "\(width)")
            // With First seen shown the Service column keeps its floor; without it, at the smallest window, 148.
            #expect(widths[1] >= (shows ? NetworkLayout.serviceMinimum : 148), "the Service column at \(width)")
            let filled = widths.reduce(0, +) + CGFloat(widths.count - 1) * 12 + 16 + 8
            #expect(abs(filled - width) <= 0.5, "the columns fill a row of \(width)")
        }
        #expect(NetworkLayout.columns(width: smallest) == [148, 148, 76, 112, 108, 28])
        #expect(NetworkLayout.columns(width: 924) == [148, 244, 76, 112, 112, 108, 28])
        #expect(NetworkLayout.columns(width: 3000)[1] > 2000)
        #expect(NetworkLayout.columns(width: 10)[1] == 0, "a width too small for the other columns leaves none")
    }

    /// At the smallest window the header and every row draw six columns, the Service column at 148, and the rest in
    /// place.
    @Test func `at the smallest window the card draws six columns`() throws {
        let rects = rects(size: NetworkPreviewContent.minimum)
        let card = try #require(rects["card"])
        #expect(card.width == 704)
        #expect(rects["header.firstSeen"] == nil)
        for place in NetworkSamples.rows.indices {
            #expect(rects["row.\(place).firstSeen"] == nil, "row \(place)")
            expectRect(rects, "row.\(place).service", left: card.minX + 16 + 148 + 12)
            expectRect(rects, "row.\(place).status", left: card.maxX - 8 - 28 - 12 - 108, width: 108)
            expectRect(rects, "row.\(place).data", left: card.minX + 16 + 148 + 12 + 148 + 12 + 76 + 12, width: 112)
        }
        expectRect(rects, "header.status", left: card.maxX - 8 - 28 - 12 - 108)
        let service = try #require(rects["row.0.service"])
        #expect(service.width <= 148 + 0.5)
    }

    /// Words wrap rather than lose what they say: "Another account on this Mac" is wider than the Service column at the
    /// smallest window, so its title takes two lines and its row grows to hold them with the address, keeping 4
    /// above and below.
    @Test func `a title in words wraps at the smallest window`() throws {
        let rects = rects(size: NetworkPreviewContent.minimum)
        let another = Self.place("another-account")
        let title = try #require(rects["row.\(another).title"])
        let band = try #require(rects["row.\(another)"])
        #expect(title.height > 30 && title.height <= 36.5, "two lines of 18: \(title.height)")
        #expect(abs(band.height - 58) <= 0.5, "the row grows to hold them, with 4 above and below: \(band.height)")
        let address = try #require(rects["row.\(another).detail"])
        #expect(abs(title.minY - (band.minY + 4)) <= 0.5 && abs(band.maxY - address.maxY - 4) <= 0.5)
        #expect(title.width <= 148 + 0.5)
        // At the first window the same title fits one line, in the row of 44.
        let wide = self.rects()
        expectRect(wide, "row.\(another).title", height: 18)
        expectRect(wide, "row.\(another)", height: 44)
    }

    /// One width decides and lays out: in the band just above the narrowest row that shows First seen, and just under
    /// it, First seen is drawn exactly when the columns drawn hold it, the Service column keeps its floor while it
    /// is shown, and the status ends at the chevron's room.
    @Test func `just above and under the threshold, First seen agrees with the columns drawn`() throws {
        let threshold = NetworkLayout.firstSeenRowWidth
        for offset in [-1, 0, 1, 8, 15, 16] as [CGFloat] {
            let size = CGSize(width: threshold + 48 + offset, height: NetworkPreviewContent.first.height)
            let rects = rects(size: size)
            let card = try #require(rects["card"])
            let shows = rects["header.firstSeen"] != nil
            #expect(shows == (offset >= 0), "First seen at a row of \(card.width)")
            #expect(NetworkLayout.showsFirstSeen(width: card.width) == shows)
            let widths = NetworkLayout.columns(width: card.width, showsFirstSeen: shows)
            for place in NetworkSamples.rows.indices {
                #expect((rects["row.\(place).firstSeen"] != nil) == shows, "row \(place) at \(card.width)")
                let service = try #require(rects["row.\(place).service"])
                #expect(service.width <= widths[1] + 0.5 && widths[1] >= NetworkLayout.serviceMinimum - 0.5)
                expectRect(rects, "row.\(place).status", width: NetworkLayout.statusColumn)
                let status = try #require(rects["row.\(place).status"])
                #expect(abs(status.maxX - (card.maxX - 8 - 28 - 12)) <= 0.5, "the status at row \(card.width)")
            }
        }
    }
}
