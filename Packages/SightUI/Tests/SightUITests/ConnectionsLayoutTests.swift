// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import Testing

/// How the path diagram shares its width, and how a verdict looks (views.md §15.8), as pure rules.
struct ConnectionsLayoutTests {
    // MARK: The path's widths

    @Test func `nodes that fit keep their own width and the lines share the rest`() {
        let path = ConnectionsLayout.path(width: 600, ideal: [110, 70, 140, 120], lines: 2, verdict: 86)
        #expect(path.nodes == [110, 70, 140, 120])
        // 600 less the verdict's 86 and the nodes' 440, in two.
        #expect(path.line == 37)
        let exact = ConnectionsLayout.path(width: 550, ideal: [110, 70, 140, 120], lines: 2, verdict: 86)
        #expect(exact.nodes == [110, 70, 140, 120] && exact.line == 12, "they fit to the point")
    }

    @Test func `where nodes do not fit the widest before the address give way first, down to one width`() {
        let one = ConnectionsLayout.path(width: 540, ideal: [110, 70, 140, 120], lines: 2, verdict: 86)
        #expect(one.line == 12)
        #expect(one.nodes == [110, 70, 130, 120], "only the widest is cut down")
        let two = ConnectionsLayout.path(width: 495, ideal: [110, 70, 140, 120], lines: 2, verdict: 86)
        #expect(two.nodes == [97.5, 70, 97.5, 120], "those cut down are of one width, and the address is whole")
        let host = ConnectionsLayout.path(width: 510, ideal: [100, 70, 900, 120], lines: 2, verdict: 86)
        #expect(host.nodes == [100, 70, 110, 120])
        let address = ConnectionsLayout.path(width: 510, ideal: [100, 70, 80, 160], lines: 2, verdict: 86)
        #expect(address.nodes == [90, 70, 80, 160], "also where the address is the widest")
    }

    /// Down to 80 for the nodes before it, or what they need where that is less.
    @Test func `the address gives way with the others where they would be too narrow without it`() {
        // 240 for the three is 80 each; a point less and all four share.
        let least = ConnectionsLayout.path(width: 510, ideal: [200, 200, 200, 160], lines: 2, verdict: 86)
        #expect(least.nodes == [80, 80, 80, 160])
        let all = ConnectionsLayout.path(width: 507, ideal: [200, 200, 200, 160], lines: 2, verdict: 86)
        #expect(all.nodes == [99.25, 99.25, 99.25, 99.25])
        let long = ConnectionsLayout.path(width: 510, ideal: [110, 70, 140, 330], lines: 2, verdict: 86)
        #expect(long.nodes == [110, 70, 110, 110])
    }

    /// Whatever the widths, the parts fill the diagram to its edge, no node is wider than its words and none is
    /// negative.
    @Test func `the parts fill the diagram, whatever their widths`() {
        for width in stride(from: CGFloat(300), through: 760, by: 23) {
            for ideal in [[110, 70, 140, 120], [30, 30, 30], [500, 20, 700, 300], [800, 800, 800]] as [[CGFloat]] {
                let lines = ideal.count - 2
                let path = ConnectionsLayout.path(width: width, ideal: ideal, lines: lines, verdict: 100)
                let total = path.nodes.reduce(0, +) + CGFloat(lines) * path.line + 100
                #expect(abs(total - width) < 0.01, "\(ideal) in \(width) take \(total)")
                #expect(zip(path.nodes, ideal).allSatisfy { $0 <= $1 && $0 > 0 })
                #expect(path.line >= 12)
            }
        }
        // No room at all is no crash.
        let none = ConnectionsLayout.path(width: 0, ideal: [10, 10], lines: 0, verdict: 86)
        #expect(none.nodes == [0, 0])
    }

    // MARK: The verdict's look

    /// A status color is never without its glyph, the colors and glyphs are the timeline's, and a pass or a connection
    /// nothing decided on has none.
    @Test func `a verdict in a color always has a glyph`() {
        let notices: [ActivityTableRow.Verdict: ActivityLine.Notice] = [
            .new: .new, .noted: .new, .held: .held, .heldAnswerNotKnown: .held,
            .stopped: .stopped, .stoppedByYou: .stopped,
        ]
        for verdict in ActivityTableRow.Verdict.allCases {
            let look = ConnectionVerdictLook(verdict)
            if let notice = notices[verdict] {
                #expect(look.ink == ActivityLead.color(notice) && look.symbol == ActivityLead.symbol(notice))
            } else {
                #expect(look.ink == SightColor.ink3, "\(verdict) is neutral")
                #expect(look.lineInk == SightColor.lineStrong && !look.isBroken)
            }
        }
        #expect(ConnectionVerdictLook(.inScope).symbol == "checkmark")
        #expect(ConnectionVerdictLook(.allowed).symbol == "checkmark")
        #expect(ConnectionVerdictLook(.notDecided).symbol == nil)
        #expect(ConnectionVerdictLook(.notAConnection).symbol == nil)
    }

    /// The line is broken for a stop and for a hold that waits, and for nothing else: for a hold whose answer is not
    /// known, a broken line would say that nothing went through, which is not known.
    @Test func `the line is broken only where nothing goes through`() {
        let broken = ActivityTableRow.Verdict.allCases.filter { ConnectionVerdictLook($0).isBroken }
        #expect(broken == [.held, .stopped, .stoppedByYou])
        for verdict in ActivityTableRow.Verdict.allCases {
            let look = ConnectionVerdictLook(verdict)
            #expect(look.lineInk == (look.isBroken ? look.ink : SightColor.lineStrong), "\(verdict)")
        }
    }
}
