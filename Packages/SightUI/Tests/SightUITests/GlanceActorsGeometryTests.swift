// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// What stands under Glance's strip laid out against the numbers of A3 and F1 (docs/engineering/views.md §16.2).
///
/// From the frames, with sizes off the scale taken to it: a section is 4 in from the content's 348, its rows' parts 8
/// more, so tiles and headings start at 12 and buttons end at 336. The heading is 28 high with its words 4 above the
/// first row; a row is 44, with a tile of 28 and 12 between its parts; the line for the rest and the line for what else
/// is online are 36; a place and a program are 28. An open row's places start under its name, at 52, and are 284 wide.
@MainActor
struct GlanceActorsGeometryTests {
    /// Where the region starts: the header's 56, the strip's 76 and the line under each.
    static let top: CGFloat = 134

    /// The footer with its line.
    static let footer: CGFloat = 45

    private static func shot(_ name: String) throws -> GlanceActorsPreviewContent.Shot {
        try #require(GlanceActorsPreviewContent.shots["glance-actors\(name)"], "no preview is named \(name)")
    }

    private static func rects(_ name: String, scheme: ColorScheme = .light) throws -> [String: CGRect] {
        try FrameCheck.rects(of: GlanceActorsPreviewContent.content(shot(name)), scheme: scheme)
    }

    // MARK: Active now, and what else is online

    @Test(arguments: [ColorScheme.light, .dark])
    func `the rows and the line under them stand where A3 has them`(scheme: ColorScheme) throws {
        let rects = try Self.rects("", scheme: scheme)
        expectRect(rects, "middle", left: 0, top: Self.top, width: 348, height: 245)
        expectRect(rects, "active.heading", left: 12, top: Self.top + 10, height: 14)
        for place in 0 ..< 4 {
            let top = Self.top + 28 + 44 * CGFloat(place)
            expectRect(rects, "row.\(place)", left: 4, top: top, width: 340, height: 44)
            expectRect(rects, "row.\(place).tile", left: 12, top: top + 8, width: 28, height: 28)
            expectRect(rects, "row.\(place).name", left: 52, top: top + 6, height: 18)
            expectRect(rects, "row.\(place).line", left: 52, top: top + 24, height: 14)
            expectRect(rects, "row.\(place).button", top: top + 8, width: 28, height: 28, right: 336)
        }
        expectRect(rects, "online.divider", left: 0, top: Self.top + 208, width: 348, height: 1)
        expectRect(rects, "online.row", left: 4, top: Self.top + 209, width: 340, height: 36)
        expectRect(rects, "online.words", left: 12, height: 18)
        expectRect(rects, "online.button", width: 28, height: 28, right: 336)
        expectRect(rects, "footer", left: 0, top: Self.top + 246, width: 348, height: 44)
        #expect(rects["row.0.places"] == nil && rects["more"] == nil && rects["notice"] == nil)
    }

    /// Each state's height, which is Glance's less its rim: loading takes what the rows will take.
    @Test(arguments: [
        ("", 245), ("-day", 208), ("-loading", 245), ("-empty", 84), ("-unavailable", 50), ("-little", 113),
        ("-much", 281), ("-offline", 208),
    ] as [(String, CGFloat)])
    func `each state is as tall as what it shows`(name: String, height: CGFloat) throws {
        let size = try FrameCheck.size(of: GlanceActorsPreviewContent.content(Self.shot(name)))
        #expect(size == CGSize(width: 348, height: Self.top + height + Self.footer))
    }

    @Test func `with nothing to show the strip and the footer meet, as before`() {
        let shot = GlanceActorsPreviewContent.Shot(actors: .listed(GlanceActorList(rows: [])))
        let rects = FrameCheck.rects(of: GlanceActorsPreviewContent.content(shot))
        #expect(rects["middle"] == nil)
        expectRect(rects, "strip", top: 57, height: 76)
        expectRect(rects, "footer", top: Self.top, height: 44)
    }

    /// F1, Very much: the line for the rest is the section's last, with a button that leads to the window.
    @Test func `the line for the rest stands under the fourth row`() throws {
        let rects = try Self.rects("-much")
        expectRect(rects, "more", left: 4, top: Self.top + 204, width: 340, height: 36)
        expectRect(rects, "more.words", left: 12, height: 18)
        expectRect(rects, "more.button", width: 28, height: 28, right: 336)
    }

    /// F1, Very little: macOS alone, named by the line, which then does not open.
    @Test func `a line that names all it counts has no button`() throws {
        let rects = try Self.rects("-little")
        expectRect(rects, "online.row", height: 36)
        #expect(rects["online.button"] == nil)
        #expect(rects["row.0.button"] != nil && rects["row.1"] == nil)
    }

    /// Where nothing would happen there is no control, and its room goes to the words.
    @Test func `with nothing to do there is no button at all`() throws {
        let region = try #require(GlanceActorsRegion(GlanceActorsSamples.veryMuch, actions: GlanceActorActions()))
        let rects = FrameCheck.rects(of: region)
        for name in ["row.0.button", "row.3.button", "more.button", "online.button"] {
            #expect(rects[name] == nil, "\(name)")
        }
        #expect(rects["more.words"] != nil && rects["online.words"] != nil)
        let open = try #require(GlanceActorsRegion(GlanceActorsSamples.claudeCodeOpen, actions: GlanceActorActions()))
        let places = FrameCheck.rects(of: open)
        #expect(places["places.more"] == nil && places["places.more.words"] != nil)
    }

    // MARK: An open row

    /// The frame's one line for each place, where every place fits on one.
    @Test func `the places stand under the name, one line each`() throws {
        let rects = try Self.rects("-open-short")
        let top = Self.top + 28 + 44
        expectRect(rects, "row.0", height: 44)
        expectRect(rects, "row.0.places", left: 4, top: top, width: 340, height: 3 * 29 + 29 + 8)
        expectRect(rects, "places.oneLine", left: 52, top: top, width: 284, height: 3 * 29)
        for place in 0 ..< 3 {
            let line = top + 29 * CGFloat(place)
            expectRect(rects, "place.\(place).divider", left: 52, top: line, width: 284, height: 1)
            expectRect(rects, "place.\(place)", left: 52, top: line + 1, width: 284, height: 28)
            expectRect(rects, "place.\(place).title", left: 52)
            expectRect(rects, "place.\(place).sent", width: 60, right: 336)
        }
        let (title, detail) = try (#require(rects["place.0.title"]), #require(rects["place.0.detail"]))
        #expect(abs(detail.minX - title.maxX - 8) <= 0.5)
        expectRect(rects, "places.more", left: 52, top: top + 3 * 29 + 1, height: 28)
        expectRect(rects, "row.1", top: top + 3 * 29 + 29 + 8)
    }

    /// Anthropic's host and GitHub's "and 2 more" do not fit beside their amounts, so on the sample day every place has
    /// what goes with its name under it.
    @Test func `where one place does not fit on a line, all have their detail under the name`() throws {
        let rects = try Self.rects("-open")
        #expect(rects["places.oneLine"] == nil && rects["places.stacked"] == nil)
        expectRect(rects, "places.detailUnder", left: 52, width: 284)
        let height = 18 + TypeStyle.dataSmall.lineHeight + 8
        for place in 0 ..< 3 {
            expectRect(rects, "place.\(place)", height: height)
            let (title, detail) = try (
                #require(rects["place.\(place).title"]), #require(rects["place.\(place).detail"])
            )
            #expect(abs(detail.minY - title.maxY) <= 1 && detail.minX == title.minX)
            expectRect(rects, "place.\(place).sent", right: 336)
        }
    }

    /// The bot's figures read "at least", and its last place is a host: neither line has room, and each amount is under
    /// what it is of.
    @Test func `where a name does not fit beside its amounts, all have them under it`() throws {
        let rects = try Self.rects("-open-bot")
        expectRect(rects, "places.stacked", left: 52, width: 284)
        expectRect(rects, "places.period", left: 52, top: Self.top + 28 + 3 * 44, height: 14)
        for place in 0 ..< 3 {
            let detail = try #require(rects["place.\(place).detail"])
            let received = try #require(rects["place.\(place).received"])
            let sent = try #require(rects["place.\(place).sent"])
            #expect(received.minX == 52 && received.minY >= detail.maxY - 0.5)
            #expect(sent.maxX <= 336.5)
        }
    }

    /// On a day of looks a place is its address and nothing else, on one line even at the longest.
    @Test func `a place with no amount and nothing under its name is one line`() throws {
        let rects = try Self.rects("-sampled")
        for place in 0 ..< 3 {
            expectRect(rects, "place.\(place)", left: 52, width: 284, height: 28)
            #expect(rects["place.\(place).title"] != nil && rects["place.\(place).detail"] == nil)
            #expect(rects["place.\(place).received"] == nil && rects["place.\(place).sent"] == nil)
        }
        expectRect(rects, "row.0", height: 44)
        expectRect(rects, "row.0.line", height: 14)
    }

    // MARK: The programs

    @Test func `the programs stand under their line, their tiles under its words`() throws {
        let rects = try Self.rects("-open-online")
        let top = Self.top + 209 + 36
        for place in 0 ..< 4 {
            let row = top + 28 * CGFloat(place)
            expectRect(rects, "program.\(place)", left: 12, top: row, width: 324, height: 28)
            expectRect(rects, "program.\(place).tile", left: 12, top: row + 4, width: 20, height: 20)
            expectRect(rects, "program.\(place).name", left: 44, height: 18)
        }
        // The last says whose it is, under its name.
        expectRect(rects, "program.4", height: 18 + 14 + 4)
        expectRect(rects, "online.button", width: 28, height: 28, right: 336)
    }

    // MARK: The states

    @Test func `the skeletons take the places of what they stand for`() throws {
        let rects = try Self.rects("-loading")
        expectRect(rects, "header", height: 56)
        #expect(rects["header.sentence"] == nil)
        expectRect(rects, "skeleton.status", left: 56, top: 14, width: 150, height: 12)
        expectRect(rects, "skeleton.detail", left: 56, top: 34, width: 96, height: 8)
        expectRect(rects, "active.heading", left: 12, top: Self.top + 10, height: 14)
        for place in 0 ..< 4 {
            let top = Self.top + 28 + 44 * CGFloat(place)
            expectRect(rects, "skeleton.\(place)", left: 4, top: top, width: 340, height: 44)
        }
        expectRect(rects, "skeleton.online", left: 0, top: Self.top + 209, height: 36)
        expectRect(rects, "strip", top: 57, height: 76)
    }

    /// What VoiceOver hears of what loads is a string of its own (`GlanceActorsHeading.loading`), so what is drawn is
    /// held here: as wide as the heading's own words, and the two are not equally wide.
    @Test func `what loads stands under the words of its own heading`() throws {
        let actions = GlanceActorsPreviewContent.everything
        let headings = [(GlanceActorsHeading.activeNow, "Active now"), (.runningNow, "Running now")]
        let widths = try headings.map { heading, words in
            let region = try #require(GlanceActorsRegion(.loading(heading), actions: actions))
            let drawn = try #require(FrameCheck.rects(of: region)["active.heading"]).width
            let text = Text(verbatim: words).networkType(.caption, weight: NetworkStyle.label).frameProbe("words")
            let expected = try #require(FrameCheck.rects(of: text)["words"]).width
            #expect(abs(drawn - expected) < 0.5, "\(words) is \(expected) wide, and \(drawn) is drawn")
            return drawn
        }
        #expect(abs(widths[0] - widths[1]) > 2)
    }

    @Test func `the sentences of a day with nothing to list stand in F1's margins`() throws {
        let empty = try Self.rects("-empty")
        expectRect(empty, "empty.words", top: Self.top + 24, height: 36)
        #expect(try #require(empty["empty.words"]).minX >= 20)
        let unavailable = try Self.rects("-unavailable")
        expectRect(unavailable, "unavailable.words", top: Self.top + 16, height: 18)
        #expect(try #require(unavailable["unavailable.glyph"]).minX >= 11.5)
        #expect(empty["row.0"] == nil && unavailable["row.0"] == nil)
    }

    @Test func `why less may be shown stands under the rows, at their edge`() throws {
        let rects = try Self.rects("-behind")
        let (row, notice) = try (#require(rects["row.1"]), #require(rects["notice"]))
        expectRect(rects, "notice", left: 12, width: 324)
        #expect(notice.minY >= row.maxY + 8 && notice.height > 14)
        #expect(rects["online"] == nil)
    }

    // MARK: What needs the person

    /// A4: the card stands between the header and the strip, with a line under it, and everything else moves down.
    @Test func `what needs the person stands above the vitals`() throws {
        let rects = try Self.rects("-needs-you")
        let height = try #require(rects["needsYou"]).height
        expectRect(rects, "needsYou", left: 0, top: 57, width: 348)
        expectRect(rects, "strip", top: 57 + height + 1, height: 76)
        expectRect(rects, "row.0", top: Self.top + height + 1 + 28)
    }

    /// The card alone, with no agent to list: the strip and the footer meet at one line, as they do with no card.
    @Test func `what needs the person adds its own line and no other`() throws {
        for actors in [nil, GlanceActors.listed(GlanceActorList(rows: []))] {
            let shot = GlanceActorsPreviewContent.Shot(actors: actors, needsYou: true)
            let rects = FrameCheck.rects(of: GlanceActorsPreviewContent.content(shot))
            let height = try #require(rects["needsYou"]).height
            #expect(rects["middle"] == nil)
            expectRect(rects, "strip", top: 57 + height + 1, height: 76)
            expectRect(rects, "footer", top: Self.top + height + 1, height: 44)
        }
    }
}
