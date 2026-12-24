// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Under Glance's strip nothing is cut but a name, at its end, with the whole in its help tag (views.md §16.2): a
/// figure, a host, an address and a sentence wrap, as tall as the same words with no limit at their width, and what
/// holds them grows and stays inside the content.
@MainActor
struct GlanceActorsWrapTests {
    /// Three labels of 63 letters, the longest a label can be.
    static let host = SessionWrapTests.host
    static let address = SessionWrapTests.address
    static let name = SessionWrapTests.name
    static let line = "Talking to an address Sight can't name yet (\(address))"
    static let sentence = Array(repeating: SessionSamples.readLessFar, count: 3).joined(separator: " ")
    /// The widest amount the formatter gives: two of them fit on one line.
    static let amount = "at least 999 bytes"
    /// A wider one than it gives, for the form that two which do not fit would take.
    static let wide = "at least 1,234,567 MB"

    static let row = GlanceActorRow(
        id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: name), project: AgentWords(name: name),
        line: AgentWords(plain: line), opens: GlanceActorsSamples.opens(name)
    )

    static let places = GlancePlaces(
        rows: [
            GlancePlaceRow(
                title: GlanceActorsSamples.cell(host, style: .data), titleContent: .host,
                detail: GlanceActorsSamples.plainCell("Not recognized"),
                received: wide, sent: wide, spokenAmounts: "received \(wide) and sent \(wide)"
            ),
            GlancePlaceRow(
                title: GlanceActorsSamples.cell(address, style: .data), titleContent: .address,
                spokenAmounts: "not known"
            ),
            GlanceActorsSamples.service(name, "\(host) and 12 more", amount, amount),
        ],
        more: sentence,
        period: sentence
    )

    static let list = GlanceActorList(
        rows: [row],
        more: sentence,
        online: GlanceOnline(
            line: sentence,
            programs: [GlanceOnline.Program(name: AgentWords(name: name), detail: sentence)],
            more: sentence
        ),
        notice: sentence,
        open: .row(row.id, places)
    )

    private static func rects(_ list: GlanceActorList) throws -> [String: CGRect] {
        let actions = GlanceActorsPreviewContent.everything
        return try FrameCheck.rects(of: #require(GlanceActorsRegion(.listed(list), actions: actions)))
    }

    private static func height(_ text: String, _ style: TypeStyle, _ width: CGFloat) -> CGFloat {
        AgentsWrapTests.height(of: text, style, width: width)
    }

    @Test func `what does not fit is as tall as the same words with no limit`() throws {
        let rects = try Self.rects(Self.list)
        let styles: [(style: TypeStyle, parts: [(name: String, text: String)])] = [
            (.caption, [
                ("row.0.line", Self.line), ("places.period", Self.sentence), ("places.more.words", Self.sentence),
            ]),
            (.data, [("place.0.title", Self.host), ("place.1.title", Self.address)]),
            (.dataSmall, [("place.2.detail", "\(Self.host) and 12 more")]),
            (.body, [
                ("place.2.title", Self.name), ("more.words", Self.sentence), ("online.words", Self.sentence),
            ]),
        ]
        for (style, parts) in styles {
            // A host's line is 16 high here, as in the Network page, where `data` alone has its own.
            let lineHeight = style == .data ? NetworkLayout.placeTitleLineHeight : style.lineHeight
            for part in parts {
                let drawn = try #require(rects[part.name], "\(part.name) was not drawn")
                let lines = Self.height(part.text, style, drawn.width) / style.lineHeight
                #expect(lines > 1.5, "\(part.name) is on one line, so it shows nothing")
                #expect(drawn.height >= lines * lineHeight - 0.5, "\(part.name) is \(drawn.height), \(lines) lines")
            }
        }
    }

    @Test func `everything stays inside the content, and nothing runs into what is under it`() throws {
        let rects = try Self.rects(Self.list)
        for (name, rect) in rects {
            #expect(rect.minX >= -0.5 && rect.maxX <= 348.5, "\(name) is \(rect)")
        }
        let order = [
            "row.0.name", "row.0.line", "places.period", "place.0.title", "place.0.detail", "place.0.received",
            "place.0.sent", "place.1.title", "place.2.title", "place.2.detail", "place.2.received", "places.more.words",
            "more.words", "online.words", "notice",
        ]
        for (one, two) in zip(order, order.dropFirst()) {
            let (above, below) = try (#require(rects[one], "\(one)"), #require(rects[two], "\(two)"))
            #expect(below.minY >= above.maxY - 0.5, "\(two) starts at \(below.minY), \(one) ends at \(above.maxY)")
        }
    }

    /// Two amounts too wide for one line take a line each; two that fit share one.
    @Test func `no amount is cut or squeezed`() throws {
        let rects = try Self.rects(Self.list)
        for (place, words) in [(0, Self.wide), (2, Self.amount)] {
            let received = try #require(rects["place.\(place).received"])
            let sent = try #require(rects["place.\(place).sent"])
            #expect((sent.minY >= received.maxY - 0.5) == (words == Self.wide), "place \(place)")
            #expect((sent.minX > received.maxX) == (words == Self.amount), "place \(place)")
            let whole = FrameCheck.rects(of: Text(verbatim: GlancePlaceRowView.drawn(.received, words))
                .sightType(.dataSmall).fixedSize().frameProbe("whole"))["whole"]
            #expect(try abs(received.width - #require(whole).width) <= 0.5)
            #expect(received.height == TypeStyle.dataSmall.lineHeight && sent.height == received.height)
        }
    }

    /// The arrow is held to its amount.
    @Test func `an amount is drawn whole beside its arrow`() {
        #expect(GlancePlaceRowView.drawn(.received, "38 MB") == "\u{2193}\u{A0}38 MB")
        #expect(GlancePlaceRowView.drawn(.sent, "at least 200 KB") == "\u{2191}\u{A0}at least 200 KB")
    }

    /// A name takes one line whatever its length, and its button and tile keep their sizes beside it.
    @Test func `a long name is cut at its end and pushes nothing out`() throws {
        let rects = try Self.rects(Self.list)
        expectRect(rects, "row.0.name", left: 52, height: 18)
        expectRect(rects, "row.0.tile", left: 12, width: 28, height: 28)
        expectRect(rects, "row.0.button", width: 28, height: 28, right: 336)
        #expect(try #require(rects["row.0.name"]).maxX <= 336 - 28 - 12 + 0.5)
        let spoken = AgentWords(name: Self.name).spoken
        #expect(GlanceSpoken.help(Self.row) == "\(spoken), \(spoken)")
        let open = try Self.rects(GlanceActorList(rows: [], online: Self.list.online, open: .online))
        expectRect(open, "program.0.name", left: 44, height: 18)
        #expect(try #require(open["program.0.detail"]).height > 28)
        #expect(try #require(open["online.more"]).height > 28)
    }
}
