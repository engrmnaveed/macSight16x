// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The geometry of "Talked to": B7's rows and fold line, and the lines under them, which no frame draws.
extension SessionGeometryTests {
    @Test(arguments: windows)
    func `a row is 28 high in the frame's columns, with a hairline above each category`(window: Window) throws {
        let rects = rects(size: window.size)
        let card = try part(rects, "ledger")
        expectRect(rects, "ledger.title", left: card.minX + 16, top: card.minY + 12, height: 14)
        var top = card.minY + 12 + 14 + 6
        for place in 0 ..< 8 {
            if place == 3 {
                #expect(rects["row.3.line"] == nil, "PyPI is in npm's category")
            } else {
                expectRect(rects, "row.\(place).line", left: card.minX, top: top, width: card.width, height: 1)
                top += 1
            }
            expectRect(rects, "row.\(place)", left: card.minX, top: top, width: card.width, height: 28)
            expectRect(rects, "row.\(place).category", left: card.minX + 16, width: 124)
            expectRect(rects, "row.\(place).name", left: card.minX + 16 + 124 + 12 + 12 + 8)
            expectRect(rects, "row.\(place).amount", width: 112, right: card.maxX - 16)
            expectRect(rects, "row.\(place).status", width: 92, right: card.maxX - 16 - 112 - 12)
            top += 28
        }
        expectRect(rects, "fold.line", top: top, height: 1)
        expectRect(rects, "fold", left: card.minX, top: top + 1, height: 28)
        expectRect(rects, "fold.words", left: card.minX + 16)
        expectRect(rects, "fold.button", height: 28, right: card.maxX - 16)
        let fold = try part(rects, "fold")
        #expect(abs(card.maxY - (fold.maxY + 8)) <= 0.5)
    }

    @Test(arguments: windows)
    func `what stays on this Mac is said on the row's one line`(window: Window) throws {
        let name = try part(rects(size: window.size), "row.6.name")
        #expect(name.height == 18)
        let line = NetworkServiceCell.line(title: SessionSamples.rows[12].name, owner: SessionSamples.rows[12].detail)
        #expect(String(line.characters) == "This Mac this Mac only")
        let alone = Text(line).sightType(.body).fixedSize().frameProbe("line")
        #expect(try #require(WindowCheck.rects(of: alone)["line"]).width <= name.width)
    }

    @Test func `show all draws fourteen rows and no fold line`() {
        let rects = rects(showsAll: true)
        #expect(rects["row.13"] != nil && rects["row.14"] == nil)
        #expect(rects["fold"] == nil && rects["fold.button"] == nil)
    }

    @Test func `a status with no glyph keeps its space, so names line up`() throws {
        let seen = SessionSamples.row(
            "seen", NetworkSamples.codeHosting, "Sample", "not known", status: .seenOnly, word: "Seen only"
        )
        let ledger = SessionSamples.ledger(caption: "", [SessionSamples.telemetry, seen, SessionSamples.filesDrop])
        let rects = rects(SessionSamples.page(timeline: nil, ledger: ledger))
        #expect(rects["row.0.glyph"] != nil && rects["row.1.glyph"] == nil)
        let names = try (0 ..< 3).map { try part(rects, "row.\($0).name").minX }
        #expect(Set(names).count == 1)
    }

    /// With none of the three a row is its name alone, from the card's edge to the card's edge, and one hairline stands
    /// above them all: no column says what parts one row from the next.
    @Test(arguments: windows)
    func `a day that can know neither names nor amounts has the destination's column alone`(window: Window) throws {
        let rects = rects(SessionSamples.sampled, size: window.size)
        let card = try part(rects, "ledger")
        for place in 0 ..< 8 {
            #expect((rects["row.\(place).line"] != nil) == (place == 0))
            expectRect(rects, "row.\(place)", left: card.minX, width: card.width, height: 28)
            expectRect(rects, "row.\(place).name", left: card.minX + 16, right: card.maxX - 16)
            for column in ["category", "glyph", "word", "status", "amount"] {
                #expect(rects["row.\(place).\(column)"] == nil, "row \(place) has a \(column)")
            }
        }
        #expect(rects["row.8"] == nil && rects["fold"] != nil && rects["note.1"] != nil)
    }

    /// Each column leaves alone and takes its room with it, the status's glyph too.
    @Test func `a column a day cannot have leaves its room to the name`() throws {
        func name(category: Bool = true, status: Bool = true, amount: Bool = true) throws -> CGRect {
            let ledger = AgentSessionLedger(
                title: .talkedTo,
                caption: nil,
                columns: AgentSessionLedger.Columns(category: category, status: status, amount: amount),
                rows: [SessionSamples.telemetry, SessionSamples.filesDrop],
                notes: []
            )
            let rects = rects(SessionSamples.page(timeline: nil, ledger: ledger))
            #expect((rects["row.0.category"] != nil) == category && (rects["row.0.amount"] != nil) == amount)
            #expect((rects["row.0.word"] != nil) == status && (rects["row.0.glyph"] != nil) == status)
            #expect((rects["row.1.line"] != nil) == category)
            return try part(rects, "row.0.name")
        }
        let all = try name()
        let (noCategory, noStatus) = try (name(category: false), name(status: false))
        #expect(abs(all.minX - noCategory.minX - (124 + 12)) <= 0.5 && abs(all.maxX - noCategory.maxX) <= 0.5)
        #expect(abs(all.minX - noStatus.minX - (12 + 8)) <= 0.5 && abs(noStatus.maxX - all.maxX - (92 + 12)) <= 0.5)
        let noAmount = try name(amount: false)
        #expect(abs(noAmount.minX - all.minX) <= 0.5 && abs(noAmount.maxX - all.maxX - (112 + 12)) <= 0.5)
    }

    /// Under the rows a hairline parts the notes from the last group; with no row they stand where the first would.
    @Test(arguments: windows)
    func `the ledger's notes are under its rows, or in their place`(window: Window) throws {
        let ledger = { (rows: [AgentSessionRow], notes: [String]) in
            SessionSamples.page(timeline: nil, ledger: SessionSamples.ledger(caption: nil, rows, notes: notes))
        }
        let under = rects(ledger([SessionSamples.telemetry], ["One.", "Another."]), size: window.size)
        let (row, card) = try (part(under, "row.0"), part(under, "ledger"))
        expectRect(under, "notes.line", left: card.minX, top: row.maxY, width: card.width, height: 1)
        expectRect(under, "notes", left: card.minX, top: row.maxY + 1, width: card.width)
        expectRect(under, "note.0", left: card.minX + 16, height: 14)
        try expectRect(under, "note.1", left: card.minX + 16, top: part(under, "note.0").maxY + 2, height: 14)
        #expect(try abs(card.maxY - (part(under, "notes").maxY + 8)) <= 0.5)
        let alone = rects(ledger([], ["No connections yet."]), size: window.size)
        let title = try part(alone, "ledger.title")
        expectRect(alone, "notes", top: title.maxY + 6, height: 28)
        #expect(alone["notes.line"] == nil && alone["row.0"] == nil && alone["fold"] == nil)
    }
}
