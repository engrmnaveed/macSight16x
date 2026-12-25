// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// How long a session has run is whole beside its name whatever the names are (docs/engineering/views.md §16.4). On a
/// day of looks each length is a lower bound, "at least 1 h 15 min", and one that lost its "at least" or its hours
/// would say another length. The project gives way to it, and then the name.
@MainActor
struct NowLengthTests {
    /// Names, each with a project: those that fit beside a length and those that never do.
    private static let names: [(name: String, project: String?)] = [
        ("Claude Code", "acme-api"), ("Claude Code", "storefront-web"), ("Claude Code", nil),
        ("A name of eighteen", "billing-service"), ("Cursor", NowWrapTests.project),
        (NowWrapTests.name, "acme-api"), (NowWrapTests.name, NowWrapTests.project), (NowWrapTests.name, nil),
    ]

    /// The widest the formatter gives in each unit: seconds, minutes, hours with minutes, and the days of the longest
    /// time that the sentences say, a thousand years.
    private static let lengths = [59, 59 * 60, 86399, 1000 * 365 * 86400 - 1].map {
        "at least " + FixedRendering.formatter.duration(.seconds($0))
    }

    private static func page(_ row: NowActorRow) -> NowPage {
        NowPage(
            status: nil,
            content: .listed(NowDay(
                actors: NowActorList(heading: .runningNow, rows: [row]), lines: NowSamples.lines(ActivitySamples.lines)
            ))
        )
    }

    private static func rects(_ row: NowActorRow, _ size: CGSize) -> [String: CGRect] {
        WindowCheck.rects(of: NowPreviewContent.content(NowPreviewContent.Shot(page: page(row), size: size)))
    }

    /// How wide words are in a style with nothing beside them.
    private static func width(_ words: String, _ style: TypeStyle) throws -> CGFloat {
        try width(Text(verbatim: words), style)
    }

    /// How wide a project is with nothing beside it, drawn as a name is.
    private static func width(ofProject project: String) throws -> CGFloat {
        try width(Text(GlanceActorsSamples.project(project).drawn(.caption)), .caption)
    }

    private static func width(_ text: Text, _ style: TypeStyle) throws -> CGFloat {
        let alone = text.sightType(style).fixedSize().frameProbe("alone")
        return try #require(WindowCheck.rects(of: alone)["alone"]).width
    }

    /// The row's words as B1 has them: from 88, and 240 wide.
    private static let end: CGFloat = 328

    // MARK: Never cut

    @Test func `the lengths are the widest of each unit`() {
        #expect(Self.lengths == [
            "at least 59 seconds", "at least 59 min", "at least 23 h 59 min", "at least 364,999 days",
        ])
    }

    /// At both sizes of the window, beside every pair of names, with every length.
    @Test(arguments: NowWrapTests.sizes)
    func `how long a session has run is never cut`(size: CGSize) throws {
        for length in Self.lengths {
            for (name, project) in Self.names {
                let rects = Self.rects(NowSamples.row(1, .agent, name, in: project, for: length), size)
                let drawn = try #require(rects["row.0.length"], "\(length) is not drawn")
                let whole = try Self.width((project == nil ? "" : " · ") + length, .caption)
                #expect(abs(drawn.width - whole) <= 0.5, "\(length) beside \(name) is \(drawn.width), not \(whole)")
                #expect(drawn.height == 14 && drawn.maxX <= Self.end + 0.5, "\(length) beside \(name) is \(drawn)")
            }
        }
    }

    @Test(arguments: NowWrapTests.sizes)
    func `a bot's state is never cut`(size: CGSize) throws {
        for state in ["Always on"] + Self.lengths.map({ "Always on · \($0)" }) {
            for name in ["OpenClaw", NowWrapTests.name] {
                let rects = Self.rects(NowSamples.row(1, .bot, name, for: state), size)
                let drawn = try #require(rects["row.0.length"], "\(state) is not drawn")
                #expect(try abs(drawn.width - Self.width(state, .caption)) <= 0.5, "\(state) beside \(name)")
                #expect(drawn.maxX <= Self.end + 0.5, "\(state) beside \(name) is \(drawn)")
            }
        }
    }

    /// Seen in the pixels, and not only in how wide it is: where the length stands, "at least", the hours and the
    /// minutes are drawn as they are with nothing beside them, and nothing is drawn over them. A text with less room
    /// than the mark that says it is cut is drawn whole, over what stands beside it.
    @Test(arguments: [ColorScheme.light, .dark])
    func `nothing is drawn over the length, however long the names before it`(scheme: ColorScheme) throws {
        for length in Self.lengths + ["at least 1 h 15 min"] {
            for (name, project) in Self.names + Self.wideLetters.map({ ("Claude Code", $0) }) {
                let row = NowActorRowView(row: NowSamples.row(1, .agent, name, in: project, for: length), place: 0)
                    .frame(width: NowLayout.cardWidth)
                    .background(SightColor.surface1)
                let place = try #require(WindowCheck.rects(of: row)["row.0.length"])
                let alone = Text(verbatim: (project == nil ? "" : " · ") + length)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .fixedSize()
                    .padding(.leading, place.minX)
                    .padding(.top, place.minY)
                    .frame(width: NowLayout.cardWidth, alignment: .leading)
                    .background(SightColor.surface1)
                let other = try Self.differing(
                    WindowCheck.pixels(of: row, scheme: scheme), WindowCheck.pixels(of: alone, scheme: scheme),
                    in: place
                )
                #expect(other == 0, "\(other) pixels of \(length) beside \(name), \(project ?? "no project")")
            }
        }
    }

    /// Projects of letters so wide that one is wider than what is left for them.
    private static let wideLetters = ["\u{FDFD}\u{FDFD}", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}-app", "漢字漢字漢字漢字"]

    /// How many pixels of a rectangle differ between two drawings, those outside either of them among them.
    private static func differing(_ one: Pixels, _ other: Pixels, in rect: CGRect) -> Int {
        let (width, height) = (min(one.width, other.width), min(one.height, other.height))
        return (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).reduce(0) { sum, row in
            sum + (Int(rect.minX * 2) ..< Int(rect.maxX * 2)).count { column in
                guard row < height, column < width else { return true }
                return (0 ..< 3).contains { channel in
                    let (first, second) = (row * one.width + column, row * other.width + column)
                    return abs(Int(one.bytes[first * 4 + channel]) - Int(other.bytes[second * 4 + channel])) > 8
                }
            }
        }
    }

    // MARK: What gives way

    /// The rule in numbers: the length whole, then the name but for the least of a project, then the project.
    @Test func `the room is shared by what each part needs`() {
        let widths = { (name: CGFloat, project: CGFloat?, length: CGFloat?) in
            NowTitleLine.widths(name: name, project: project, length: length, in: 240)
        }
        #expect(widths(80, 50, 90) == NowTitleLine.Widths(name: 80, project: 50), "everything fits")
        #expect(widths(80, 90, 110) == NowTitleLine.Widths(name: 80, project: 42), "the project gives way")
        #expect(widths(120, 90, 110) == NowTitleLine.Widths(name: 98, project: 24), "and then the name")
        #expect(widths(500, 500, 110) == NowTitleLine.Widths(name: 98, project: 24))
        #expect(widths(500, 10, 110) == NowTitleLine.Widths(name: 112, project: 10), "a short project is whole")
        #expect(widths(500, nil, 110) == NowTitleLine.Widths(name: 122, project: 0))
        #expect(widths(500, nil, nil) == NowTitleLine.Widths(name: 240, project: 0))
        #expect(widths(80, 500, nil) == NowTitleLine.Widths(name: 80, project: 152))
    }

    /// The project first, so that who runs stays readable, and then the name.
    @Test(arguments: NowWrapTests.sizes)
    func `the project gives way before the name`(size: CGSize) throws {
        let row = { (project: String, length: String) in
            Self.rects(NowSamples.row(1, .agent, "Claude Code", in: project, for: length), size)
        }
        let (name, short) = try (Self.width("Claude Code", .bodyStrong), Self.width(ofProject: "acme-api"))
        let fits = row("acme-api", "at least 50 min")
        expectRect(fits, "row.0.name", left: 88, width: name, height: 18)
        expectRect(fits, "row.0.project", width: short, height: 14)

        let cut = row("storefront-web", "at least 22 h 45 min")
        expectRect(cut, "row.0.name", left: 88, width: name, height: 18)
        let project = try #require(cut["row.0.project"])
        #expect(try project.width < Self.width(ofProject: "storefront-web") - 0.5 && project.width > 0)
    }

    /// The length stands against the project, with the dot between them, and against the name where there is none.
    @Test func `the three stand on one line, as one`() throws {
        for (name, project) in Self.names {
            let rects = Self.rects(
                NowSamples.row(1, .agent, name, in: project, for: "at least 50 min"), NowPreviewContent.first
            )
            let (named, length) = try (#require(rects["row.0.name"]), #require(rects["row.0.length"]))
            #expect(named.minX == 88 && named.height == 18)
            guard project != nil else {
                #expect(rects["row.0.project"] == nil && abs(length.minX - named.maxX - 8) <= 0.5)
                continue
            }
            let place = try #require(rects["row.0.project"])
            #expect(abs(place.minX - named.maxX - 8) <= 0.5 && abs(length.minX - place.maxX) <= 0.5)
        }
    }

    @Test func `a project with no length to say stands alone`() {
        let rects = Self.rects(NowSamples.row(1, .agent, "Codex", in: "acme-api", for: nil), NowPreviewContent.first)
        #expect(rects["row.0.project"] != nil && rects["row.0.length"] == nil)
    }
}
