// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The destinations card's geometry against B9 (views.md §5.1, §15), drawn whole with no height limit, since a region
/// that scrolls draws nothing into an image. The numbers are B9's: `.view`'s insets (20 above, 24 at the sides); `.nr`
/// (the columns 148, the room left, 76, 84 where this has 112 for "At least 999 MB sent", 104 where this has 112 for
/// the US 12-hour clock, 120 where this has 108, and 28, 12 apart, 16 in before and 8 after, rows at least 36 high,
/// the Unrecognized rows 44, a 1 px `line` above a group); `.nr.h` (28 high, `surface-2`); `.cat` (a 16 px symbol, 8
/// from the name); `.who` (marks 6 apart); `.st` (a glyph 6 from the word).
@MainActor
struct NetworkGeometryTests {
    /// The places in the sample ledger, by id.
    static let places = Dictionary(uniqueKeysWithValues: NetworkSamples.rows.enumerated().map { ($1.id.rawValue, $0) })

    static func place(_ id: String) -> Int {
        places[id] ?? -1
    }

    func rects(
        _ page: NetworkPage? = NetworkSamples.cardPage,
        size: CGSize = NetworkPreviewContent.first
    ) -> [String: CGRect] {
        WindowCheck.rects(of: NetworkPreviewContent.content(page, size: size))
    }

    /// Every size of the card that is not a token, with the frame each cites.
    @Test func `the sizes that are not tokens are the frame's, or say why not`() {
        #expect(NetworkLayout.categoryColumn == 148) // B9 .nr
        #expect(NetworkLayout.usedByColumn == 76) // B9 .nr
        #expect(NetworkLayout.dataColumn == 112) // B9 .nr's 84, widened for "At least 999 MB sent" (110)
        #expect(NetworkLayout.firstSeenColumn == 112) // B9 .nr's 104, widened for "New today, 12:59 PM" (111)
        #expect(NetworkLayout.statusColumn == 108) // B9 .nr's 120, less what Data today needs; "Stopped by you" is 104
        #expect(NetworkLayout.disclosureColumn == 28) // B9 .nr, and the chevron button's width
        #expect(NetworkLayout.columnGap == 12 && NetworkLayout.rowLeading == 16 && NetworkLayout.rowTrailing == 8)
        #expect(NetworkLayout.categoryGap == 8 && NetworkLayout.categorySymbol == 16) // .cat, svg.ic
        #expect(NetworkLayout.usedByGap == 6 && NetworkLayout.statusGap == 6) // .who, .st
        #expect(NetworkLayout.placeTitleLineHeight == 16) // the host's `line-height: 16px`
        #expect(SightSize.sizeRow == 36 && SightSize.sizeRow2 == 44 && SightSize.sizeRowCompact == 28)
        #expect(NetworkLayout.rowHeight(.service) == 36 && NetworkLayout.rowHeight(.place) == 44)
        #expect(NetworkLayout.headerHeight == 28) // .nr.h
        #expect(NetworkLayout.rowPadding == 4) // not in the frame: for a row that grows (below)
        #expect(NetworkLayout.usedByMarks == 3) // B9's GitHub: the column holds three marks
    }

    @Test func `the card sits in the content's insets, the header 28 high on top`() throws {
        let rects = rects()
        expectRect(rects, "card", left: 24, top: 20, width: 924)
        let card = try #require(rects["card"])
        expectRect(rects, "header", left: card.minX, top: card.minY, width: card.width, height: 28)
        expectRect(rects, "row.0", left: card.minX, top: card.minY + 28, width: card.width, height: 36)
        let last = NetworkSamples.rows.count - 1
        let end = try #require(rects["row.\(last)"]).maxY
        #expect(abs(card.maxY - end) <= 0.5, "the card ends with its last row")
    }

    /// A ledger with no row is never handed to the view (an empty day is a page of its own); it draws its header alone.
    @Test func `an empty ledger draws its header alone`() {
        let empty = rects(NetworkSamples.card(NetworkLedger(rows: [])))
        #expect(empty["card"] != nil && empty["header"] != nil && empty["row.0"] == nil && empty["fold"] == nil)
    }

    /// Rows follow one another with nothing between them: a group's hairline is drawn inside the row (B9's
    /// `border-top` under `box-sizing: border-box`), so it does not add a point. A row is 36 high and a place 44, or as
    /// tall as its Service cell needs with 4 above and below when that is more: at the first window a second line
    /// that does not fit one line wraps to two (the fix round's F4), so the three Unrecognized rows whose words are
    /// wider than the column are 52, and the browsers' row, whose title is in words, is 54.
    @Test func `rows are 36 high, a place 44 or what its cell needs, and follow one another`() throws {
        let rects = rects()
        var top = try #require(rects["header"]).maxY
        var grown = 0
        for (place, row) in NetworkSamples.rows.enumerated() {
            let minimum: CGFloat = row.form == .service ? 36 : 44
            let service = try #require(rects["row.\(place).service"])
            let height = max(minimum, service.height + 8)
            expectRect(rects, "row.\(place)", top: top, height: height)
            grown += height > minimum ? 1 : 0
            top += height
        }
        #expect(grown == 4, "three Unrecognized rows and the browsers', whose second line wraps: \(grown)")
        let heights: [(String, CGFloat)] = [
            ("anthropic", 36), ("pypi", 36), ("this-mac", 36), ("another-account", 44), ("files-drop", 52),
            ("browsers", 54),
        ]
        for (id, height) in heights {
            let band = try #require(rects["row.\(Self.place(id))"])
            #expect(abs(band.height - height) <= 0.5, "\(id): \(band.height)")
        }
    }

    /// The columns in B9's order and places at the first window (924 wide): 148, the room left (244), 76, 112, 112, 108
    /// and 28, 12 apart.
    @Test func `the columns line up under their titles`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        let widths = NetworkLayout.columns(width: card.width)
        #expect(widths == [148, 244, 76, 112, 112, 108, 28], "\(widths)")
        var lefts: [CGFloat] = []
        var left = card.minX + 16
        for width in widths {
            lefts.append(left)
            left += width + 12
        }
        #expect(abs(left - 12 - (card.maxX - 8)) <= 0.5, "the last column ends 8 before the card's edge")
        for (column, place) in [("category", 0), ("service", 1), ("usedBy", 2), ("firstSeen", 4), ("status", 5)] {
            let title = try #require(rects["header.\(column)"], "\(column)")
            #expect(abs(title.minX - lefts[place]) <= 0.5, "\(column) starts at \(lefts[place]), not \(title.minX)")
        }
        let data = try #require(rects["header.data"])
        #expect(abs(data.maxX - (lefts[3] + widths[3])) <= 0.5, "Data today's title at its trailing edge")
        for (place, row) in NetworkSamples.rows.enumerated() {
            let band = try #require(rects["row.\(place)"])
            expectRect(rects, "row.\(place).service", left: lefts[1])
            expectRect(rects, "row.\(place).usedBy", left: lefts[2], width: widths[2])
            expectRect(rects, "row.\(place).data", left: lefts[3], width: widths[3])
            expectRect(rects, "row.\(place).firstSeen", left: lefts[4], width: widths[4])
            expectRect(rects, "row.\(place).status", left: lefts[5], width: widths[5])
            #expect(rects["row.\(place).chevron"] == nil, "no chevron at 1× (the lead's ruling Q8)")
            let service = try #require(rects["row.\(place).service"])
            #expect(service.width <= widths[1] + 0.5, "\(place): the service stays in its column")
            #expect(abs(service.midY - band.midY) <= 0.5, "\(place): the service is centred on the row")
            _ = row
        }
    }

    /// The category's symbol and name stand on the first row of each group (B9: `.cat`), the symbol in a 16 pt box and
    /// the name 8 after it, and on no other row.
    @Test func `the category is named on the first row of each group`() throws {
        let rects = rects()
        let starts = [
            "anthropic", "github", "npm", "gmail", "toolchain-telemetry", "this-mac", "browsers", "another-account",
        ]
        for (place, row) in NetworkSamples.rows.enumerated() {
            let isStart = starts.contains(row.id.rawValue)
            #expect((rects["row.\(place).symbol"] != nil) == isStart, "\(row.id.rawValue)")
            #expect((rects["row.\(place).category"] != nil) == isStart, "\(row.id.rawValue)")
            guard isStart else { continue }
            let band = try #require(rects["row.\(place)"])
            let symbol = try #require(rects["row.\(place).symbol"])
            #expect(symbol.width == 16 && symbol.height == 16)
            #expect(abs(symbol.midY - band.midY) <= 0.5, "\(row.id.rawValue): centred on the row")
            expectRect(rects, "row.\(place).category", left: symbol.maxX + 8)
            let name = try #require(rects["row.\(place).category"])
            #expect(name.maxX <= 24 + 16 + 148 + 0.5, "\(row.id.rawValue): the name stays in its column")
        }
        // The rows that do not start a group.
        for id in ["pypi", "telegram", "files-drop", "staging", "audio-stream"] {
            let place = Self.place(id)
            #expect(rects["row.\(place)"] != nil && rects["row.\(place).symbol"] == nil, "\(id)")
        }
    }

    /// A hairline stands above the first row of each group but the first, across the card, 1 high, inside the row.
    @Test func `a hairline stands above each group but the first`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        let starts = ["github", "npm", "gmail", "toolchain-telemetry", "this-mac", "browsers", "another-account"]
        for (place, row) in NetworkSamples.rows.enumerated() {
            let band = try #require(rects["row.\(place)"])
            if starts.contains(row.id.rawValue) {
                expectRect(rects, "row.\(place).line", left: card.minX, top: band.minY, width: card.width, height: 1)
            } else {
                #expect(rects["row.\(place).line"] == nil, "\(row.id.rawValue)")
            }
        }
    }

    /// Used by: marks 20 across, 6 apart, from the column's leading edge; GitHub's three fill the column's 76 (3 × 20 +
    /// 2 × 6); more than three are two marks and a count beside them, inside the column.
    @Test func `the marks are 20 across and 6 apart, in the column`() throws {
        let rects = rects()
        let github = Self.place("github")
        let column = try #require(rects["row.\(github).usedBy"])
        for mark in 0 ..< 3 {
            let rect = try #require(rects["row.\(github).mark.\(mark)"], "mark \(mark)")
            #expect(rect.width == 20 && rect.height == 20)
            #expect(abs(rect.minX - (column.minX + CGFloat(mark) * 26)) <= 0.5, "mark \(mark) at \(rect.minX)")
        }
        #expect(rects["row.\(github).more"] == nil)
        let gmail = Self.place("gmail")
        #expect(rects["row.\(gmail).mark.1"] != nil && rects["row.\(gmail).mark.2"] == nil)
    }

    @Test func `more than three users are two marks and a count, inside the column`() throws {
        let crowd = NetworkSamples.users(
            [.agent, .agent, .other, .system], more: 8, "Claude Code, Cursor and 10 more"
        )
        let row = NetworkRow(
            id: NetworkRow.Identity("crowd"), group: NetworkSamples.codeHosting, form: .service,
            title: NetworkSamples.cell("GitHub"), detail: NetworkSamples.cell("GitHub, Inc."), users: crowd,
            data: NetworkSamples.size("28 MB"), firstSeen: "Seen before", status: .inScope, statusText: "In scope"
        )
        let rects = rects(NetworkSamples.card(NetworkLedger(rows: [row])))
        let column = try #require(rects["row.0.usedBy"])
        #expect(rects["row.0.mark.0"] != nil && rects["row.0.mark.1"] != nil && rects["row.0.mark.2"] == nil)
        let count = try #require(rects["row.0.more"], "the count")
        let second = try #require(rects["row.0.mark.1"])
        #expect(abs(count.minX - (second.maxX + 6)) <= 0.5, "6 after the second mark")
        #expect(count.maxX <= column.maxX + 0.5, "the count stays in the column: \(count.maxX) of \(column.maxX)")
    }

    /// The status's glyph is 6 before its word, and the neutral statuses without a glyph have the word alone.
    @Test func `the status is a glyph and a word, 6 apart`() throws {
        let rects = rects()
        for id in ["anthropic", "toolchain-telemetry", "files-drop"] {
            let place = Self.place(id)
            let glyph = try #require(rects["row.\(place).glyph"], "\(id)")
            let word = try #require(rects["row.\(place).word"], "\(id)")
            #expect(abs(word.minX - (glyph.maxX + 6)) <= 0.5, "\(id): the word 6 after the glyph")
            let band = try #require(rects["row.\(place)"])
            #expect(abs(glyph.midY - band.midY) <= 1.5 && abs(word.midY - band.midY) <= 0.5, "\(id)")
        }
        let seenOnly = Self.place("another-account")
        #expect(rects["row.\(seenOnly).glyph"] == nil && rects["row.\(seenOnly).word"] != nil)
        let status = try #require(rects["row.\(Self.place("anthropic")).status"])
        let word = try #require(rects["row.\(Self.place("anthropic")).word"])
        #expect(word.minX >= status.minX + 10 + 6 - 0.5, "the word after a 10 pt glyph and the gap")
    }

    /// A place's two lines sit in its row, at least 44: the title 16 high (18 in words) over the second line, 14 a
    /// line, the two centred; a second line in words that is wider than the column wraps to two lines.
    @Test func `a place's two lines sit in its row, at least 44`() throws {
        let rects = rects()
        for id in ["browsers", "files-drop", "staging", "another-account"] {
            let place = Self.place(id)
            let band = try #require(rects["row.\(place)"])
            let title = try #require(rects["row.\(place).title"], "\(id)")
            let detail = try #require(rects["row.\(place).detail"], "\(id)")
            #expect(detail.minY >= title.maxY - 0.5, "\(id): the second line is beneath the title")
            #expect(title.minY >= band.minY && detail.maxY <= band.maxY, "\(id): both inside the row")
            #expect(abs((title.minY + detail.maxY) / 2 - band.midY) <= 0.5, "\(id): the two centred")
            #expect(band.height >= 44, "\(id)")
        }
        expectRect(rects, "row.\(Self.place("browsers")).detail", height: 28)
        expectRect(rects, "row.\(Self.place("another-account")).detail", height: 14)
        expectRect(rects, "row.\(Self.place("files-drop")).detail", height: 28)
        expectRect(rects, "row.\(Self.place("files-drop")).title", height: 16)
        expectRect(rects, "row.\(Self.place("another-account")).title", height: 18)
    }

    /// Another account's row draws no mark where Used by is not known, and so does any row given no actor: a mark
    /// beside "Not known" would claim more than is known (the fix round's F7). The marks are the actors it was given.
    @Test func `a row draws marks only for the actors it was given`() {
        let rects = rects()
        let another = Self.place("another-account")
        #expect(rects["row.\(another).usedBy"] != nil && rects["row.\(another).mark.0"] == nil)
        let none = NetworkSamples.Sample(
            id: "none", group: NetworkSamples.codeHosting, title: "Service", detail: "Owner",
            users: NetworkSamples.users([], "Not known"), data: NetworkSamples.notKnown
        ).row
        let bare = self.rects(NetworkSamples.card(NetworkLedger(rows: [none])))
        #expect(bare["row.0.mark.0"] == nil && bare["row.0.more"] == nil)
        let given = self.rects(NetworkSamples.card(NetworkLedger(rows: [NetworkSamples.wholeRow])))
        #expect(given["row.0.mark.0"] != nil && given["row.0.mark.1"] == nil)
    }

    /// A service's name and owner are one line, the owner after the name, in the one row of 36.
    @Test func `a service's name and owner share one line`() throws {
        let rects = rects()
        let anthropic = try #require(rects["row.0.service"])
        #expect(anthropic.height <= 18.5, "one line of body: \(anthropic.height)")
        #expect(rects["row.0.title"] == nil && rects["row.0.detail"] == nil)
    }
}
