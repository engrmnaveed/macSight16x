// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// On the Now page nothing is cut but a name and what goes with it, both whole in the row's help tag (views.md §16.4):
/// a sentence, a figure, a host and an address wrap, as tall as the same words with no limit at their width, and what
/// holds them grows and stays inside the page.
@MainActor
struct NowWrapTests {
    static let host = SessionWrapTests.host
    static let address = SessionWrapTests.address
    static let name = SessionWrapTests.name
    static let sentence = Array(repeating: SessionSamples.readLessFar, count: 3).joined(separator: " ")
    static let project = "a-project-whose-folder-has-a-name-that-goes-on-for-longer-than-any-card-has-room-for"
    static let length = "1 h 57 min"
    static let line = "Connected to an address on a private network (\(address))."

    static let row = NowActorRow(
        id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: name),
        about: NowSamples.about(project, length), line: AgentWords(plain: line), places: AgentWords(plain: sentence)
    )

    static let page = NowPage(
        status: GlanceStatus(sentence: sentence, detail: sentence),
        content: .listed(NowDay(
            actors: NowActorList(
                rows: [
                    row,
                    NowActorRow(
                        id: AgentRow.Identity(2), kind: .agent, name: AgentWords(name: "Cursor"),
                        about: NowSamples.about(project, length)
                    ),
                ],
                more: sentence
            ),
            lines: NowSamples.lines([
                ActivitySamples.line(2, .agent, minutesAgo: 0.98, [
                    .lead("New:", .new), .name(name), .words(" contacted "), .name(host), .words("."),
                ]),
                ActivitySamples.line(1, .agent, minutesAgo: 90, [.name(name), .words(" ran.")]),
            ]),
            notice: sentence
        ))
    )

    private static func rects(_ size: CGSize) -> [String: CGRect] {
        WindowCheck.rects(of: NowPreviewContent.whole(NowPreviewContent.Shot(page: page, size: size)))
    }

    nonisolated static let sizes = [CGSize(width: 972, height: 708), CGSize(width: 752, height: 548)]

    @Test(arguments: sizes)
    func `what does not fit is as tall as the same words with no limit`(size: CGSize) throws {
        let rects = Self.rects(size)
        let check = { (name: String, text: String, style: TypeStyle) in
            let drawn = try #require(rects[name], "\(name) was not drawn")
            let height = AgentsWrapTests.height(of: text, style, width: drawn.width)
            #expect(height > style.lineHeight * 1.5, "\(name) is on one line, so it shows nothing")
            #expect(drawn.height >= height - 0.5, "\(name) is \(drawn.height), not \(height)")
        }
        try check("status.sentence", Self.sentence, .display)
        try check("status.detail", Self.sentence, .body)
        try check("row.0.sentence", Self.line, .body)
        try check("row.0.places", Self.sentence, .caption)
        try check("more.words", Self.sentence, .body)
        try check("entry.0.sentence", "New: \(Self.name) contacted \(Self.host).", .body)
    }

    @Test(arguments: sizes)
    func `everything stays inside the page, and nothing runs into what is under it`(size: CGSize) throws {
        let rects = Self.rects(size)
        for (name, rect) in rects where name != "content" {
            #expect(rect.minX >= 23.5 && rect.maxX <= size.width - 23.5, "\(name) is \(rect)")
        }
        for order in [
            [
                "status.sentence", "status.detail", "row.0.name", "row.0.sentence", "row.0.places", "row.1.name",
                "more.words", "notice", "vitals",
            ],
            ["status.detail", "lines.heading", "entry.0.sentence", "entry.1.sentence", "notice"],
        ] {
            for (one, two) in zip(order, order.dropFirst()) {
                let (above, below) = try (#require(rects[one], "\(one)"), #require(rects[two], "\(two)"))
                #expect(below.minY >= above.maxY - 0.5, "\(two) starts at \(below.minY), \(one) ends at \(above.maxY)")
            }
        }
    }

    /// The time is whole beside a sentence of any length: the widest that the formatter gives.
    @Test(arguments: sizes)
    func `a long line leaves its time whole`(size: CGSize) throws {
        let rects = Self.rects(size)
        let time = Text(verbatim: "59 seconds ago").sightType(.caption).fixedSize().frameProbe("time")
        let width = try #require(WindowCheck.rects(of: time)["time"]).width
        #expect(try abs(#require(rects["entry.0.time"]).width - width) <= 0.5)
        expectRect(rects, "entry.0.time", right: size.width - 24)
    }

    /// What goes with a name is cut in its middle, so the length of the session at its end stays: two rows that differ
    /// in the length alone look different, and two that are the same do not.
    @Test func `how long a session has run shows, however long the names before it`() throws {
        let drawn = { (length: String) in
            let row = NowActorRow(
                id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: Self.name),
                about: NowSamples.about(Self.project, length)
            )
            let view = NowActorRowView(row: row, place: 0).frame(width: NowLayout.cardWidth)
            return try WindowCheck.pixels(of: view, scheme: .light).bytes
        }
        let one = try drawn("1 h 57 min")
        let differing = { (other: [UInt8]) in zip(one, other).count { abs(Int($0) - Int($1)) > 40 } }
        #expect(try differing(drawn("1 h 57 min")) == 0)
        #expect(try differing(drawn("1 h 24 min")) > 40)
    }

    /// A name takes one line whatever its length, and leaves room for what goes with it.
    @Test func `a long name and a long project share the line, and both are whole in the help tag`() throws {
        let rects = Self.rects(CGSize(width: 972, height: 708))
        expectRect(rects, "row.0.name", left: 88, height: 18)
        for name in ["row.0.about", "row.1.about"] {
            expectRect(rects, name, height: 14)
            let about = try #require(rects[name])
            #expect(about.maxX <= 328.5 && about.width >= 100, "\(name) is \(about)")
        }
        #expect(NowSpoken.help(Self.row) == "\(Self.name), “\(Self.project)” · \(Self.length)")
    }
}
