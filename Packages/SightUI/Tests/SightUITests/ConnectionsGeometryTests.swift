// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the connections list and the inspector put their parts, against B10 (views.md §15.8), in the first window's
/// content area (972 × 708) and in the smallest (752 × 548). The frame's window is 1180 wide with a 208 sidebar, the
/// same content width, so its numbers are held as they are; every departure is named.
@MainActor
struct ConnectionsGeometryTests {
    private func rects(
        _ connection: InspectedConnection? = ConnectionSamples.hold,
        list: ConnectionList? = nil,
        openHelp: InspectedFact.Kind? = nil,
        size: CGSize = ConnectionPreviewContent.first
    ) -> [String: CGRect] {
        WindowCheck.rects(of: ConnectionPreviewContent.content(connection, list: list, openHelp: openHelp, size: size))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: The two halves

    @Test func `the pane is 640 at the trailing side and as high as the window, the list has the rest`() {
        let rects = rects()
        expectRect(rects, "list", left: 0, width: 332)
        expectRect(rects, "pane", left: 332, top: 0, width: 640, height: 708)
        expectRect(rects, "pane.line", left: 332, top: 0, width: 1, height: 708)
    }

    @Test func `with none selected the list has the whole width`() {
        let rects = rects(nil)
        #expect(rects["pane"] == nil)
        expectRect(rects, "list", left: 0, width: 972)
        expectRect(rects, "list.card", left: 24, width: 972 - 24 - 12)
    }

    // MARK: The list (B10: `.tr`)

    @Test func `the list has its insets, its chips and its card`() throws {
        let rects = rects()
        expectRect(rects, "list.heading", left: 24)
        expectRect(rects, "list.chip.0", top: 20, height: 20)
        expectRect(rects, "list.chip.1", top: 20, height: 20)
        expectRect(rects, "list.card", left: 24, top: 52, width: 296)
        expectRect(rects, "header", left: 24, top: 52, width: 296, height: 28)
        let card = try part(rects, "list.card")
        expectRect(rects, "list.caption", left: 24, top: card.maxY + 12)
    }

    /// The columns: the time in 76 where the frame has 56, 8 between, and the verdict's glyph in the last 16.
    @Test func `each row has its time, its host and its glyph in their columns`() throws {
        let rects = rects()
        expectRect(rects, "header.time", left: 32, width: 76)
        expectRect(rects, "header.host", left: 116)
        var top: CGFloat = 80
        for place in 0 ..< 5 {
            let row = try part(rects, "row.\(place)")
            #expect(abs(row.minY - top) <= 0.5, "row \(place) starts at \(row.minY)")
            // 28 with its hairline inside; the last host takes two lines of 14, 4 above and below.
            #expect(abs(row.height - (place == 4 ? 36 : 28)) <= 0.5, "row \(place) is \(row.height)")
            expectRect(rects, "row.\(place).line", left: 24, top: top, width: 296, height: 1)
            expectRect(rects, "row.\(place).time", left: 32, width: 76)
            expectRect(rects, "row.\(place).host", left: 116, width: 172)
            let glyph = try part(rects, "row.\(place).glyph")
            #expect(abs(glyph.midX - 304) <= 0.5 && abs(glyph.midY - row.midY) <= 0.5, "glyph \(place)")
            top += row.height
        }
    }

    /// The widest clock time fits its column: "10:00:00 PM" and one with the widest digits are not cut.
    @Test func `the widest time fits the Time column`() {
        let time = NetworkTextCheck.naturalHeight(
            "10:00:00\u{202F}PM", type: .dataSmall, lineHeight: 14, width: ConnectionsLayout.timeColumn
        )
        #expect(time == 14)
        let host = NetworkTextCheck.naturalHeight(
            "files.drop.example", type: .dataSmall, lineHeight: 14, width: ConnectionsLayout.hostMinimum
        )
        #expect(host == 14, "the least host column holds the sample's host on one line")
    }

    // MARK: The path (B10)

    @Test func `the path is a line of nodes 40 high across the pane's content`() throws {
        let rects = rects()
        expectRect(rects, "path", left: 353, top: 12, width: 599, height: 40)
        for name in ["path.actor", "path.process", "path.host", "path.address", "path.verdict"] {
            expectRect(rects, name, top: 12, height: 40)
        }
        let actor = try part(rects, "path.actor")
        let process = try part(rects, "path.process")
        let host = try part(rects, "path.host")
        let verdict = try part(rects, "path.verdict")
        let address = try part(rects, "path.address")
        #expect(abs(actor.minX - 353) <= 0.5 && abs(address.maxX - 952) <= 0.5, "from edge to edge")
        let first = process.minX - actor.maxX, second = host.minX - process.maxX
        #expect(abs(first - second) <= 0.5 && first >= 12, "the plain lines share what is left: \(first), \(second)")
        #expect(abs(verdict.minX - host.maxX) <= 0.5 && abs(address.minX - verdict.maxX) <= 0.5)
        #expect(verdict.width >= 86)
        // B10: `padding: 4px 8px`, the tile and `gap: 6px`, and 3 above the verdict's word.
        let mark = try part(rects, "path.mark"), title = try part(rects, "path.actor.title")
        #expect(abs(mark.minX - (actor.minX + 8)) <= 0.5 && abs(title.minX - (mark.maxX + 6)) <= 0.5)
        let name = try part(rects, "path.host.title"), word = try part(rects, "path.verdict.word")
        #expect(abs(name.minX - (host.minX + 8)) <= 0.5)
        #expect(abs(word.minY - (verdict.minY + 3)) <= 1)
    }

    @Test func `a path with no process has three nodes and one plain line`() throws {
        let rects = rects(ConnectionSamples.anotherAccount)
        #expect(rects["path.process"] == nil && rects["path.mark"] == nil)
        let actor = try part(rects, "path.actor"), host = try part(rects, "path.host")
        let address = try part(rects, "path.address")
        #expect(host.minX - actor.maxX >= 11.5)
        #expect(abs(address.maxX - 952) <= 0.5)
    }

    // MARK: The facts (B10: `.kv`)

    @Test func `the summary is under the path and the sections in two columns`() throws {
        let rects = rects()
        expectRect(rects, "summary", left: 353, top: 64)
        let summary = try part(rects, "summary")
        expectRect(rects, "who", left: 353, top: summary.maxY + 12, width: 287.5)
        expectRect(rects, "place", left: 664.5, top: summary.maxY + 12, width: 287.5)
        let who = try part(rects, "who"), place = try part(rects, "place")
        // Under Where, where the frame has it beside How (M4-06), below the taller of the two above.
        expectRect(rects, "amount", left: 664.5, top: max(who.maxY, place.maxY) + 12, width: 287.5)
        let held = try part(rects, "fact.heldFor")
        expectRect(rects, "closing", left: 664.5, top: held.maxY + 4)
    }

    @Test func `a fact is a label in 112, its question mark and its value`() throws {
        let rects = rects()
        for kind in ["process", "pid", "signedBy"] {
            expectRect(rects, "fact.\(kind)", left: 353, height: 22)
            expectRect(rects, "fact.\(kind).label", left: 353, height: 18)
            expectRect(rects, "fact.\(kind).value", left: 473, width: 287.5 - 120)
            let label = try part(rects, "fact.\(kind).label")
            expectRect(
                rects, "fact.\(kind).question.circle",
                left: label.maxX + 4, top: label.midY - 8, width: 16, height: 16
            )
            expectRect(rects, "fact.\(kind).question", width: 28, height: 28)
        }
        // Agent's chip is 20 high, 6 after the name.
        let name = try part(rects, "fact.actor.line.0")
        expectRect(rects, "fact.actor", height: 24)
        expectRect(rects, "fact.actor.chip", left: name.maxX + 6, height: 20)
        let glyph = try part(rects, "fact.category.glyph"), word = try part(rects, "fact.category.line.0")
        #expect(abs(glyph.maxX + 6 - word.minX) <= 1, "the dashed circle is 6 before the word")
        // The parent chain's lines are 14 apart, 2 below the label's top.
        let chain = try part(rects, "fact.parentChain.label")
        expectRect(rects, "fact.parentChain.line.0", top: chain.minY + 2, height: 14)
        expectRect(rects, "fact.parentChain.line.1", top: chain.minY + 16, height: 14)
    }

    /// The target of a "?" is 28 and the facts are 22 apart, so two targets overlap at their edges, but none reaches
    /// over another's circle: a click on a circle always asks that circle's question.
    @Test func `no question mark's target covers another's circle`() throws {
        for connection in ConnectionSamples.states.map(\.connection) {
            let rects = rects(connection)
            let kinds = connection.explained.map { "fact.\($0).question" }
            for one in kinds {
                for other in kinds where other != one {
                    let target = try part(rects, one), circle = try part(rects, "\(other).circle")
                    #expect(!target.insetBy(dx: 0.25, dy: 0.25).intersects(circle), "\(one) over \(other)")
                }
            }
        }
    }

    /// An open "?" draws its answer under its own fact, as wide as the column, and moves the facts below it.
    @Test func `an open question mark's answer is a box under its fact`() throws {
        let closed = rects(), open = rects(openHelp: .pid)
        #expect(closed["fact.pid.answer"] == nil)
        let label = try part(open, "fact.pid.label")
        let answer = try part(open, "fact.pid.answer")
        expectRect(open, "fact.pid.answer", left: 353, width: 287.5)
        #expect(answer.minY >= label.maxY)
        let moved = try part(open, "fact.signedBy").minY - part(closed, "fact.signedBy").minY
        #expect(abs(moved - answer.height) <= 0.5, "Signed by moved by \(moved), the answer is \(answer.height)")
        #expect(open.keys.filter { $0.hasSuffix(".answer") } == ["fact.pid.answer"], "one at a time")
        // Beside it nothing moves: the other column's facts stay.
        #expect(open["fact.owner"] == closed["fact.owner"])
    }

    // MARK: A narrow window (ruling Q14)

    @Test func `below 924 the list is one column and the pane has the rest`() throws {
        #expect(ConnectionsLayout.wideWidth == 924 && ConnectionsLayout.narrowListWidth == 152)
        let wide = rects(size: CGSize(width: 924, height: 708))
        expectRect(wide, "pane", left: 284, width: 640)
        expectRect(wide, "row.0.host", width: 124)
        let narrow = rects(size: CGSize(width: 923, height: 708))
        expectRect(narrow, "list", left: 0, width: 152)
        expectRect(narrow, "pane", left: 152, width: 771)
        let smallest = rects(size: ConnectionPreviewContent.minimum)
        expectRect(smallest, "pane", left: 152, width: 600)
        #expect(smallest["header.host"] == nil && smallest["row.0.host"] == nil)
        expectRect(smallest, "list.card", left: 24, width: 116)
        for place in 0 ..< 5 {
            expectRect(smallest, "row.\(place).time", left: 32, width: 76)
            let glyph = try part(smallest, "row.\(place).glyph")
            #expect(abs(glyph.midX - 124) <= 0.5, "the glyph is as far from the card's edge as the time")
            expectRect(smallest, "row.\(place)", height: 28)
        }
    }

    @Test func `with none selected the smallest window keeps the hosts`() {
        let rects = rects(nil, size: ConnectionPreviewContent.minimum)
        #expect(rects["row.0.host"] != nil && rects["header.host"] != nil)
        expectRect(rects, "list", width: 752)
    }

    /// The chip after the actor's name goes to a line of its own where it does not fit, and the name stays whole.
    @Test func `the actor's chip never makes the name wrap`() throws {
        let rects = rects(size: ConnectionPreviewContent.minimum)
        let name = try part(rects, "fact.actor.line.0"), chip = try part(rects, "fact.actor.chip")
        #expect(abs(name.height - 18) <= 0.5, "one line: \(name.height)")
        #expect(chip.minY >= name.maxY && abs(chip.minX - name.minX) <= 0.5)
    }

    /// The pane made for another connection than the one selected is not drawn (`ConnectionSelection.shown`): the pane
    /// is there and empty.
    @Test func `the pane is empty until the selected connection's content is made`() {
        let view = WindowContentArea {
            ConnectionsView(
                ConnectionSamples.list, inspected: ConnectionSamples.known,
                selection: .constant(ConnectionSamples.hold.id), openHelp: .constant(nil)
            )
        }
        .environment(\.connectionsScroll, false)
        .frame(width: 972, height: 708)
        let rects = WindowCheck.rects(of: view)
        expectRect(rects, "pane", left: 332, width: 640, height: 708)
        #expect(rects["pane.content"] == nil && rects["path"] == nil && rects["summary"] == nil)
    }
}
