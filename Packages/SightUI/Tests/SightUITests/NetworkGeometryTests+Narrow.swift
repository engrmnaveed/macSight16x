// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The ledger in a narrow window (views.md §15.2; a proposal for the owner's look, following the Activity table's
/// rule, §13.10): B9 is drawn at one width, and at the smallest window (960, a card of 704) its columns do not fit with
/// the Service column left 48. First seen leaves, in the header and every row, exactly when the Service column would
/// fall under its floor; the words stay in each row's VoiceOver reading.
extension NetworkGeometryTests {
    /// The narrowest row that shows First seen is 824: 16 + 8 in the padding, the six other columns (568) and the
    /// Service column at 160, and six gaps of 12.
    @Test func `in a narrow row First seen leaves, and the Service column keeps its floor`() {
        let threshold: CGFloat = 16 + 8 + 148 + 76 + 84 + 112 + 120 + 28 + 160 + 6 * 12
        #expect(threshold == 824)
        #expect(NetworkLayout.firstSeenRowWidth == threshold)
        #expect(NetworkLayout.showsFirstSeen(width: threshold))
        #expect(!NetworkLayout.showsFirstSeen(width: threshold - 0.5))
        let smallest = WindowLayout.detailSize(window: WindowLayout.minimumSize).width - 48
        #expect(smallest == 704)
        for width in stride(from: smallest, through: 1400, by: 4) {
            let widths = NetworkLayout.columns(width: width)
            let shows = NetworkLayout.showsFirstSeen(width: width)
            #expect(widths.count == (shows ? 7 : 6), "\(width)")
            #expect(widths[1] >= NetworkLayout.serviceMinimum, "the Service column at \(width): \(widths[1])")
            let filled = widths.reduce(0, +) + CGFloat(widths.count - 1) * 12 + 16 + 8
            #expect(abs(filled - width) <= 0.5, "the columns fill a row of \(width)")
        }
        #expect(NetworkLayout.columns(width: smallest) == [148, 164, 76, 84, 120, 28])
        #expect(NetworkLayout.columns(width: 924) == [148, 260, 76, 84, 112, 120, 28])
        #expect(NetworkLayout.columns(width: 3000)[1] > 2000)
        #expect(NetworkLayout.columns(width: 10)[1] == 0, "a width too small for the other columns leaves none")
    }

    /// At the smallest window the header and every row draw six columns, the Service column at 164, and the rest in
    /// place.
    @Test func `at the smallest window the card draws six columns`() throws {
        let rects = rects(size: NetworkPreviewContent.minimum)
        let card = try #require(rects["card"])
        #expect(card.width == 704)
        #expect(rects["header.firstSeen"] == nil)
        for place in NetworkSamples.rows.indices {
            #expect(rects["row.\(place).firstSeen"] == nil, "row \(place)")
            expectRect(rects, "row.\(place).service", left: card.minX + 16 + 148 + 12)
            expectRect(rects, "row.\(place).status", left: card.maxX - 8 - 28 - 12 - 120, width: 120)
            expectRect(rects, "row.\(place).data", left: card.minX + 16 + 148 + 12 + 164 + 12 + 76 + 12, width: 84)
        }
        expectRect(rects, "header.status", left: card.maxX - 8 - 28 - 12 - 120)
        let service = try #require(rects["row.0.service"])
        #expect(service.width <= 164 + 0.5)
    }

    /// Words wrap rather than lose what they say: "Another account on this Mac" is wider than the Service column at the
    /// smallest window, so its title takes two lines and its row grows to hold them with the address, where a host is
    /// cut at its head.
    @Test func `a title in words wraps at the smallest window, and a host is cut`() throws {
        let rects = rects(size: NetworkPreviewContent.minimum)
        let another = Self.place("another-account")
        let title = try #require(rects["row.\(another).title"])
        let band = try #require(rects["row.\(another)"])
        #expect(title.height > 30 && title.height <= 36.5, "two lines of 18: \(title.height)")
        #expect(abs(band.height - 58) <= 0.5, "the row grows to hold them, with 4 above and below: \(band.height)")
        let address = try #require(rects["row.\(another).detail"])
        #expect(abs(title.minY - (band.minY + 4)) <= 0.5 && abs(band.maxY - address.maxY - 4) <= 0.5)
        #expect(title.width <= 164 + 0.5)
        let first = try #require(rects["row.\(Self.place("files-drop")).title"])
        expectRect(rects, "row.\(Self.place("files-drop")).title", height: 16)
        #expect(first.width <= 164 + 0.5, "a host stays in its column, on one line")
        // At the first window the same title fits one line.
        let wide = self.rects()
        expectRect(wide, "row.\(another).title", height: 18)
        expectRect(wide, "row.\(another)", height: 44)
    }

    /// One width decides and lays out: in the band just above the narrowest row that shows First seen, and just under
    /// it, First seen is drawn exactly when the columns drawn hold it, the Service column keeps its floor, and the
    /// status ends at the chevron's room.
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

    /// A host is cut at its head, so its end, which says whose it is, stays, and what is drawn ends with the host's
    /// end (the lead's ruling F1 on M2-11, which Network keeps). Drawn at the smallest window: the long host starts
    /// with the ellipsis, whose ink sits only at the baseline, and ends with a letter, whose ink reaches the x-height.
    /// The whole registrable domain fits the Service column even after the ellipsis, for these two.
    @Test func `a host is cut at its head, and what is drawn ends with the host's end`() throws {
        #expect(NetworkStyle.truncation(.hostOrAddress) == .head && NetworkStyle.truncation(.words) == .tail)
        let hosts = ["api.github.com.evil.example", "accounts.google.com.verify-login.example"]
        let rows = hosts.enumerated().map { index, host in
            NetworkSamples.place(
                "host-\(index)", host, users: NetworkSamples.users([.other], "Zed"), data: NetworkSamples.notKnown
            )
        }
        let view = NetworkPreviewContent.content(
            .ledger(NetworkLedger(rows: rows)), size: NetworkPreviewContent.minimum
        )
        let rects = WindowCheck.rects(of: view)
        let pixels = try WindowCheck.pixels(of: view, scheme: .light)
        let background = rgba(.surface1, .light)
        for (place, host) in hosts.enumerated() {
            let drawn = try #require(rects["row.\(place).title"], "\(host)")
            #expect(drawn.width <= 164 + 0.5, "\(host) stays in its column")
            let last = inkHeight(
                pixels,
                in: CGRect(x: drawn.maxX - 4, y: drawn.minY, width: 4, height: drawn.height),
                background: background
            )
            #expect(last >= 8, "\(host): the last glyph drawn is a letter, \(last) pixels of ink")
            if host.count > 30 {
                let first = inkHeight(
                    pixels,
                    in: CGRect(x: drawn.minX, y: drawn.minY, width: 4, height: drawn.height),
                    background: background
                )
                #expect(first > 0 && first <= 4, "\(host): cut at its head, \(first) pixels of ink")
            }
        }
        // The registrable domain, with the ellipsis before it, fits the column: nothing inside it is cut.
        let rect = WindowCheck.rects(of: HStack(spacing: 0) {
            Text(verbatim: "\u{2026}verify-login.example").sightType(.data, lineHeight: 16).fixedSize()
                .frameProbe("domain")
        })
        #expect(try #require(rect["domain"]).width <= 164)
    }

    /// How many rows of pixels, at 2×, hold ink in a rectangle given in points.
    func inkHeight(_ pixels: Pixels, in rect: CGRect, background: [Int]) -> Int {
        let columns = Int(rect.minX * 2) ..< Int(rect.maxX * 2)
        return (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).count { row in
            columns.contains { column in
                let pixel = pixels[column, row] ?? background
                return zip(pixel.prefix(3), background).contains { abs($0 - $1) > 60 }
            }
        }
    }
}
