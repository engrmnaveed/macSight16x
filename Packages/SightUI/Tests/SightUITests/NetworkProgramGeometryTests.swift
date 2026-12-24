// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the parts of the card by program stand (views.md §15.9). No frame draws it, so these hold what it is built
/// from: B9's header, padding and last line, the timeline's mark, and the Agents list's row that opens.
@MainActor
struct NetworkProgramGeometryTests {
    /// The card's widths at the first window and at the smallest, with the Address column each leaves.
    static let widths: [(card: CGFloat, address: CGFloat)] = [(924, 556), (704, 336)]

    static func rects(
        _ programs: NetworkPrograms = NetworkSamples.programs,
        width: CGFloat = 924,
        open: [NetworkProgramRow] = []
    ) -> [String: CGRect] {
        WindowCheck.rects(of: NetworkPreviewContent.programs(programs, width: width, open: open))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    private func one(_ row: NetworkProgramRow) -> NetworkPrograms {
        NetworkPrograms(rows: [row])
    }

    // MARK: The sizes

    @Test func `its sizes are the frames', or say why not`() {
        #expect(NetworkLayout.programLine == ActivityLayout.tile && NetworkLayout.programLine == 20)
        #expect(NetworkLayout.programPadding == SightSpacing.space2 && NetworkLayout.programGap == SightSpacing.space2)
        #expect(NetworkLayout.programLine + 2 * NetworkLayout.programPadding == SightSize.sizeRow)
        #expect(NetworkLayout.programUsedByColumn == 240 && NetworkLayout.programLastSeenColumn == 72)
        #expect(NetworkLayout.programLineGap == 2)
    }

    @Test func `the three columns line up under their titles at both widths`() {
        for width in Self.widths {
            #expect(NetworkLayout.programColumns(width: width.card) == [240, width.address, 72])
            let rects = Self.rects(width: width.card)
            expectRect(rects, "header", left: 0, top: 0, width: width.card, height: 28)
            let lefts: [CGFloat] = [16, 16 + 240 + 12, width.card - 16 - 72]
            for (title, left) in zip(["usedBy", "address", "lastSeen"], lefts) {
                expectRect(rects, "header.\(title)", left: left)
            }
            for (place, row) in NetworkSamples.programs.rows.enumerated() {
                let first = row.title == nil ? "address.0" : "title"
                expectRect(rects, "program.\(place).mark", left: 16 + 12 + 8, width: 20, height: 20)
                expectRect(rects, "program.\(place).name", left: 16 + 12 + 8 + 20 + 8)
                expectRect(rects, "program.\(place).\(first)", left: lefts[1])
                expectRect(rects, "program.\(place).lastSeen", left: lefts[2])
            }
            expectRect(rects, "thisMac.users", left: lefts[1])
            expectRect(rects, "thisMac.lastSeen", left: lefts[2])
        }
    }

    // MARK: The rows

    /// However many lines a cell has, the mark, the name, the count or the lone address, and the time stand on one
    /// line, 8 under the row's top.
    @Test func `each cell's first line is on the mark's`() throws {
        let rects = Self.rects()
        for (place, row) in NetworkSamples.programs.rows.enumerated() {
            let (band, mark) = try (part(rects, "program.\(place)"), part(rects, "program.\(place).mark"))
            #expect(abs(mark.minY - band.minY - 8) <= 0.5)
            for cell in ["name", row.title == nil ? "address.0" : "title", "lastSeen"] {
                let rect = try part(rects, "program.\(place).\(cell)")
                #expect(abs(rect.midY - mark.midY) <= 0.5, "\(place).\(cell): \(rect.midY), \(mark.midY)")
            }
        }
    }

    @Test func `rows follow one another, one line in 36, with a hairline between`() throws {
        let rects = Self.rects()
        var top = try part(rects, "header").maxY
        for (place, row) in NetworkSamples.programs.rows.enumerated() {
            let band = try part(rects, "program.\(place)")
            expectRect(rects, "program.\(place)", left: 0, top: top, width: 924)
            #expect((rects["program.\(place).line"] != nil) == (place > 0), "no line above the first row")
            if row.title == nil {
                #expect(abs(band.height - 36) <= 0.5, "one address: \(band.height)")
            }
            top = band.maxY
        }
        expectRect(rects, "thisMac", left: 0, top: top, width: 924, height: 36)
        expectRect(rects, "thisMac.line", top: top, height: 1)
        #expect(try abs(part(rects, "card").maxY - part(rects, "thisMac").maxY) <= 0.5, "the card ends with it")
    }

    /// The lines under a count: 2 apart, and how many more there are last.
    @Test func `a program's newest addresses stand under its count`() throws {
        let rects = Self.rects()
        let title = try part(rects, "program.0.title")
        let (first, second) = try (part(rects, "program.0.address.0"), part(rects, "program.0.address.1"))
        #expect(first.minY >= title.maxY && abs(second.minY - first.maxY - 2) <= 0.5)
        #expect(try abs(part(rects, "program.0.more").minY - second.maxY - 2) <= 0.5)
        #expect(rects["program.0.address.2"] == nil, "fifteen addresses show two until the row is opened")
    }

    // MARK: Opening

    /// What a row already shows stays where it is, and the rest comes under it; the row's own count of what does not
    /// show gives way to them.
    @Test func `an open row adds its other addresses under those it showed`() throws {
        let row = NetworkSamples.programs.rows[0]
        for width in Self.widths {
            let (closed, open) = (Self.rects(width: width.card), Self.rects(width: width.card, open: [row]))
            for name in ["mark", "name", "title", "address.0", "address.1", "lastSeen"] {
                let before = try part(closed, "program.0.\(name)")
                expectRect(open, "program.0.\(name)", left: before.minX, top: before.minY)
            }
            var bottom = try part(open, "program.0.address.1").maxY
            for line in 2 ..< row.lines.count {
                let address = try part(open, "program.0.address.\(line)")
                expectRect(open, "program.0.address.\(line)", left: 268, top: bottom + 2)
                bottom = address.maxY
            }
            #expect(open["program.0.more"] == nil && closed["program.0.opened"] == nil)
            #expect(try abs(part(open, "program.0").maxY - bottom - 8) <= 0.5)
            expectRect(open, "program.1", top: bottom + 8)
        }
    }

    @Test func `a row that shows everything has no chevron and does not open`() {
        let row = NetworkSamples.programs.rows[4]
        #expect(!row.isExpandable)
        let (closed, open) = (Self.rects(), Self.rects(open: [row]))
        #expect(closed == open && closed["program.4.chevron"] == nil && closed["program.0.chevron"] != nil)
    }

    /// What is still not listed, and what is not kept, end an open row.
    @Test func `an open row ends with what it does not list`() throws {
        let row = NetworkSamples.program(
            "a", .other, "A program", title: "At least 120 addresses", addresses: (1 ... 5).map { "203.0.113.\($0)" },
            moreWhenClosed: "118 more addresses", moreWhenOpened: "20 more addresses",
            notes: ["2 connections went to places Sight doesn't keep."]
        )
        let (closed, open) = (Self.rects(one(row)), Self.rects(one(row), open: [row]))
        for (rects, last) in [(closed, "address.1"), (open, "address.4")] {
            let more = try part(rects, "program.0.more")
            #expect(try abs(more.minY - part(rects, "program.0.\(last)").maxY - 2) <= 0.5)
            #expect(try abs(part(rects, "program.0.note.0").minY - more.maxY - 2) <= 0.5)
        }
    }

    // MARK: Nothing is cut

    /// The longest address there is stands on one line at the smallest window, and a host wraps.
    @Test func `an address is on one line at the smallest window`() throws {
        let row = NetworkSamples.program(
            "a", .other, "A program", title: "2 addresses", addresses: [NetworkWrapTests.ipv6, "192.0.2.1"]
        )
        let rects = Self.rects(one(row), width: 704)
        let address = try part(rects, "program.0.address.0")
        #expect(address.height == 16 && address.width <= 336 + 0.5, "\(address)")
        let host = NetworkProgramRow(
            id: NetworkRow.Identity("b"), actor: .other, name: NetworkSamples.cell("A program"),
            lines: [.init(text: NetworkSamples.cell(NetworkWrapTests.veryLongHost, style: .data), content: .host)],
            lastSeen: "Now"
        )
        let whole = NetworkTextCheck.naturalHeight(
            NetworkWrapTests.veryLongHost, type: .data, lineHeight: 16, width: 336
        )
        #expect(whole > 16)
        #expect(try abs(part(Self.rects(one(host), width: 704), "program.0.address.0").height - whole) <= 0.5)
    }

    /// Beside the address in one line where both have room, and under it, 2 apart, where they have not.
    @Test func `what an address says of itself is beside it, or under one too long for that`() throws {
        let row = NetworkProgramReferenceTests.local
        for (width, height) in [(CGFloat(924), CGFloat(16)), (704, 16 + 2 + 14)] {
            let rects = Self.rects(one(row), width: width)
            let (short, long) = try (part(rects, "program.0.address.0"), part(rects, "program.0.address.1"))
            let plain = try part(rects, "program.0.address.2")
            #expect(abs(short.height - 16) <= 0.5 && short.width > plain.width + 8, "\(short), \(plain)")
            #expect(abs(long.height - height) <= 0.5, "\(long) at \(width)")
            #expect(abs(long.minY - short.maxY - 2) <= 0.5 && abs(plain.minY - long.maxY - 2) <= 0.5)
        }
    }

    /// A name takes two lines and then loses its end, and the row grows to hold them.
    @Test func `a long name wraps to two lines at most`() throws {
        for (name, height) in [
            ("Claude Code Helper", CGFloat(18)), ("A program left over from Claude Code's session", 36),
            (String(repeating: "A name that goes on. ", count: 9), 36),
        ] {
            let rects = Self.rects(one(NetworkSamples.program("a", .other, name, addresses: ["192.0.2.1"])))
            let rect = try part(rects, "program.0.name")
            #expect(abs(rect.height - height) <= 0.5 && rect.width <= 192.5, "\(name): \(rect)")
            #expect(try abs(part(rects, "program.0").height - max(36, height + 16)) <= 0.5)
        }
    }

    @Test(arguments: ["Now", "12:59\u{202F}PM", "12:59\u{202F}AM", "23:59"])
    func `a time is on one line in its column`(words: String) {
        let width = NetworkFitTests.width(of: NetworkProgramLastSeen(words: words, probe: "a"))
        #expect(width <= NetworkLayout.programLastSeenColumn, "\(words) is \(width) wide")
    }

    // MARK: Around the rows

    /// Another account's places have no row here, and a list with none is still there to say so.
    @Test func `a card with no row draws its header and what is not listed`() {
        let view = NetworkPreviewContent.programs(
            NetworkPrograms(rows: []), width: 924, notListed: ["And 2 more places of another account, not listed here."]
        )
        let rects = WindowCheck.rects(of: view)
        #expect(rects["program.0"] == nil && rects["thisMac"] == nil)
        expectRect(rects, "fold", left: 0, top: 28, height: 28)
        expectRect(rects, "fold.notListed.0", left: 16)
    }

    /// B9's last line, under this Mac's row.
    @Test func `the last line says how many apps do not show`() throws {
        let view = NetworkPreviewContent.programs(
            NetworkSamples.programs, width: 924, fold: NetworkFold(words: "16 more apps.", showAll: "Show all 26")
        )
        let rects = WindowCheck.rects(of: view)
        try expectRect(rects, "fold", left: 0, top: part(rects, "thisMac").maxY, width: 924, height: 28)
        expectRect(rects, "fold.showAll", right: 924 - 16)
    }

    /// The page around it is the one B9's card stands in.
    @Test func `the page of such a day stands as any other's`() throws {
        let rects = WindowCheck.rects(of: NetworkPreviewContent.content(
            NetworkSamples.sampledDay, size: CGSize(width: 972, height: 900)
        ))
        expectRect(rects, "summary.sentence", left: 24, top: 20, height: 20)
        let last = try part(rects, "note.4")
        expectRect(rects, "card", left: 24, top: last.maxY + 16, width: 924)
        try expectRect(rects, "covers", left: 24, top: part(rects, "card").maxY + 16, height: 14)
    }
}
