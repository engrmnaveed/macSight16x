// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// Nothing on a session's page is cut (views.md §14.8): a name, a host, an address, a figure or a sentence that does
/// not fit wraps, as tall as the same words with no limit at their width, and what holds it grows.
@MainActor
struct SessionWrapTests {
    nonisolated static let sizes = [CGSize(width: 972, height: 708), CGSize(width: 752, height: 548)]

    /// A long host: three labels of 63 letters, the longest a label can be.
    static let host = Array(repeating: String(repeating: "a", count: 63), count: 3).joined(separator: ".")
        + ".example"
    static let address = "[2001:db8:aaaa:bbbb:cccc:dddd:eeee:ffff]:65535"
    static let name = "An agent whose maker gave it a name that goes on for much longer than any header has room for"
    static let service = "A service with a name so long that no column of any window this app opens at can hold it"
        + " on one line, however wide"
    static let words = "Read a credentials file with a name that is far longer than the rest of the lane can hold"

    /// As a language that takes three times the room of English would have it.
    static let notice = Array(repeating: SessionSamples.readLessFar, count: 3).joined(separator: " ")

    static let page: AgentSessionPage = {
        let samples = SessionSamples.self
        return AgentSessionPage(
            id: AgentRow.Identity(9),
            header: AgentSessionHeader(
                kind: .agent, name: AgentWords(name: name), project: AgentWords(name: name + name),
                state: AgentWords(plain: "Working for 50 min")
            ),
            notReadAgain: notice,
            summary: samples.summary([("In this session ", false), (name, true), (" ran 212 commands.", false)]),
            notice: notice,
            timeline: samples.timeline(files: .seen(
                [AgentSessionTimeline.Read(time: samples.time(9, 39), words: AgentWords(plain: words))],
                total: "at least 1,204 sensitive reads"
            )),
            ledger: AgentSessionLedger(caption: "3 services", rows: [
                samples.row("host", NetworkSamples.unrecognized, host, "sent at least 1,023 MB", content: .host),
                samples.row("address", NetworkSamples.unrecognized, address, "nothing was sent", content: .address),
                samples.row("service", NetworkSamples.analytics, service, "received 1 KB", detail: service),
            ], notes: [AgentWords(plain: notice), AgentWords(plain: "The next one.")])
        )
    }()

    private func rects(_ size: CGSize) -> [String: CGRect] {
        WindowCheck.rects(of: SessionPreviewContent.content(Self.page, size: size))
    }

    /// A part of the page, the words it shows and the type they are set in.
    struct Part {
        let name: String
        let text: String
        let style: TypeStyle
    }

    @Test(arguments: sizes)
    func `what does not fit is as tall as the same words with no limit`(size: CGSize) throws {
        let rects = rects(size)
        let parts = [
            Part(name: "header.name", text: Self.name, style: .title),
            Part(name: "row.0.name", text: Self.host, style: .dataSmall),
            Part(name: "row.1.name", text: Self.address, style: .dataSmall),
            Part(name: "row.0.amount", text: "sent at least 1,023 MB", style: .caption),
            Part(name: "read.0.words", text: Self.words, style: .caption),
        ]
        for part in parts {
            let drawn = try #require(rects[part.name], "\(part.name) was not drawn")
            let unlimited = AgentsWrapTests.height(of: part.text, part.style, width: drawn.width)
            #expect(drawn.height >= unlimited - 0.5, "\(part.name) is \(drawn.height), it needs \(unlimited)")
        }
        let host = try #require(rects["row.0.name"])
        #expect(host.height > 14, "the host takes more than a line")
        // Beside its glyph, which takes 14 of the line's width at least, the notice wraps into several lines.
        for name in ["notReadAgain", "notice"] {
            let notice = try #require(rects[name])
            let words = AgentsWrapTests.height(of: Self.notice, .caption, width: notice.width - 14)
            #expect(notice.height >= words - 0.5 && words > 14, "\(name) is \(notice.height), it needs \(words)")
        }
        // As does a note under the rows, which has no glyph.
        let note = try #require(rects["note.0"])
        let needs = AgentsWrapTests.height(of: Self.notice, .caption, width: note.width)
        #expect(note.height >= needs - 0.5 && needs > 14, "the note is \(note.height), it needs \(needs)")
        // A name and what goes with it are one line of text in two styles, and wrap as one.
        let row = try #require(Self.page.ledger?.rows.last)
        let drawn = try #require(rects["row.2.name"])
        let line = Text(NetworkServiceCell.line(title: row.name, owner: row.detail))
            .sightType(.body)
            .frame(width: drawn.width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("line")
        let unlimited = try #require(WindowCheck.rects(of: line)["line"]).height
        #expect(drawn.height >= unlimited - 0.5 && unlimited > 36, "\(drawn.height), it needs \(unlimited)")
    }

    @Test(arguments: sizes)
    func `what holds long words grows, and nothing runs into what is under it`(size: CGSize) throws {
        let rects = rects(size)
        let order = ["header", "notReadAgain", "summary", "notice", "timeline", "ledger"]
        for (one, two) in zip(order, order.dropFirst()) {
            let (above, below) = try (#require(rects[one]), #require(rects[two]))
            #expect(abs(below.minY - (above.maxY + 16)) <= 0.5, "\(two)")
        }
        let (first, next) = try (#require(rects["note.0"]), #require(rects["note.1"]))
        let (notes, card) = try (#require(rects["notes"]), #require(rects["ledger"]))
        #expect(abs(next.minY - (first.maxY + 2)) <= 0.5 && next.maxY <= notes.maxY && notes.maxY <= card.maxY)
        for (place, part) in [(0, "name"), (0, "amount"), (1, "name"), (2, "name")] {
            let row = try #require(rects["row.\(place)"])
            let words = try #require(rects["row.\(place).\(part)"])
            #expect(row.minY + 4 <= words.minY + 0.5 && words.maxY + 4 <= row.maxY + 0.5, "row \(place), \(part)")
        }
        let lane = try #require(rects["files"])
        let words = try #require(rects["read.0.words"])
        let axis = try #require(rects["axis"])
        #expect(words.height > 14 && words.maxY <= lane.maxY + 0.5 && lane.maxY + 6 <= axis.minY + 0.5)
        #expect(try words.maxX <= #require(rects["files.lane"]).maxX + 0.5)
        let total = try #require(rects["files.total"])
        #expect(total.height > 18, "a total that does not fit wraps too")
    }

    @Test(arguments: sizes)
    func `the chip and the tile keep their sizes beside a long name`(size: CGSize) {
        let rects = rects(size)
        expectRect(rects, "header.tile", width: 48, height: 48)
        expectRect(rects, "header.chip", height: 20)
        #expect((rects["header.chip"]?.maxX ?? .infinity) <= size.width - 24 + 0.5)
    }
}
