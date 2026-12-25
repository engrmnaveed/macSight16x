// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// Glance whole with the agents under its strip (docs/engineering/views.md §16.2): its height up to the 640 pt it may
/// take, what stays in place past that, what a caller that gives no agents and nothing that needs the person gets, and
/// what is built again as the vitals change each second.
@MainActor
struct GlanceActorsViewTests {
    private static let samples = GlanceActorsSamples.self
    private static let strip = GlanceContent.strip(GlanceSamples.calm)

    private static func glance(
        _ actors: GlanceActors?,
        limit: CGFloat = GlanceWindow.maximumHeight,
        content: GlanceContent = strip
    ) -> GlanceView<EmptyView> {
        GlanceView(content, actors: actors, heightLimit: limit, actions: GlanceViewTests.actions)
    }

    private static func height(_ view: some View) -> CGFloat {
        GlanceChromeTests.size(of: view, scheme: .dark).height
    }

    /// Forty programs, open: far more than the limit holds.
    private static let long = GlanceActors.listed(GlanceActorList(
        rows: samples.rows,
        online: GlanceOnline(
            line: "38 apps and macOS are also online.",
            programs: (1 ... 40).map { GlanceOnline.Program(name: AgentWords(name: "App \($0)")) },
            more: "12 more."
        ),
        open: .online
    ))

    // MARK: Its height

    /// Glance is its content's height and the rim's 12, with the same content in a region that can scroll.
    @Test func `while it fits, Glance is as tall as what it shows`() {
        for (actors, height) in [
            (Self.samples.atTenOhTwo, 387), (Self.samples.withApps, 424), (.loading(.activeNow), 424),
            (Self.samples.empty, 263),
            (Self.samples.veryLittle, 292), (Self.samples.veryMuch, 460),
        ] as [(GlanceActors, CGFloat)] {
            #expect(Self.height(Self.glance(actors)) == height + 12)
            #expect(Self.height(Self.glance(actors, limit: .infinity)) == height + 12)
        }
    }

    /// F1, Very much: "The list never grows the popover past 640 px." The header, the vitals and the footer stay where
    /// they are, and what is between the last two scrolls.
    @Test(arguments: [640, 500, 400] as [CGFloat])
    func `past the limit Glance stops at it, header, strip and footer whole`(limit: CGFloat) {
        #expect(Self.height(Self.glance(Self.long, limit: .infinity)) > 1500)
        let glance = Self.glance(Self.long, limit: limit)
        #expect(GlanceChromeTests.size(of: glance, scheme: .dark) == CGSize(width: 360, height: limit))
        let rects = GlanceChromeTests.rects(of: glance, scheme: .dark)
        expectRect(rects, "header", left: 6, top: 6, width: 348, height: 56)
        expectRect(rects, "strip", left: 6, top: 6 + 57, width: 348, height: 76)
        expectRect(rects, "middle.region", left: 6, top: 6 + 134, width: 348, height: limit - 12 - 134 - 45)
        expectRect(rects, "footer", left: 6, top: limit - 6 - 44, width: 348, height: 44)
    }

    /// What needs the person takes the height it needs from what scrolls, and never gives any up: its words are whole
    /// however little is left under the strip.
    @Test(arguments: [640, 400] as [CGFloat])
    func `past the limit what needs the person is whole, and less is left to scroll`(limit: CGFloat) throws {
        let card = Text(verbatim: Array(repeating: "Something needs the person now.", count: 12).joined(separator: " "))
        let glance = { (limit: CGFloat) in
            GlanceView(
                Self.strip, actors: Self.long, needsYou: card, heightLimit: limit, actions: GlanceViewTests.actions
            )
        }
        let whole = try #require(GlanceChromeTests.rects(of: glance(.infinity), scheme: .light)["needsYou"]).height
        #expect(whole > 60)
        #expect(Self.height(glance(limit)) == limit)
        let rects = GlanceChromeTests.rects(of: glance(limit), scheme: .light)
        expectRect(rects, "needsYou", top: 6 + 57, height: whole)
        expectRect(rects, "strip", top: 6 + 57 + whole + 1, height: 76)
        expectRect(rects, "middle.region", height: limit - 12 - 134 - 45 - whole - 1)
        expectRect(rects, "footer", top: limit - 6 - 44, height: 44)
    }

    /// Every row of the sample day fits when it is open, on a display with room for 640. The bot's, whose amounts stand
    /// under what they are of, scrolls where there is a line for what else is online too.
    @Test func `an open row fits without scrolling`() {
        let bot = Self.samples.list(online: nil, open: .row(Self.samples.openClaw.id, Self.samples.openClawPlaces))
        for actors in [Self.samples.claudeCodeOpen, bot, Self.samples.sampled] {
            #expect(Self.height(Self.glance(actors)) < GlanceWindow.maximumHeight)
        }
        #expect(Self.height(Self.glance(Self.samples.openClawOpen)) == GlanceWindow.maximumHeight)
    }

    // MARK: What is not there

    /// A caller that gives no agents has the strip and the footer meet, as before there were any.
    @Test func `with no agents and nothing that needs the person nothing is added`() {
        let before = GlanceChromeTests.inAppHeight
        #expect(Self.height(Self.glance(nil)) == before)
        #expect(Self.height(Self.glance(.listed(GlanceActorList(rows: [])))) == before)
        let rects = GlanceChromeTests.rects(of: Self.glance(nil, limit: .infinity), scheme: .light)
        #expect(rects["needsYou"] == nil && rects["middle"] == nil && rects["header.sentence"] != nil)
    }

    /// What needs the person is a value: given `nil` it draws no region, no line and no height, whatever its type.
    @Test func `a card that is not there leaves no trace`() {
        let glance = { (card: Text?) in
            GlanceView(
                Self.strip, actors: Self.samples.withApps, needsYou: card, heightLimit: .infinity,
                actions: GlanceViewTests.actions
            )
        }
        #expect(Self.height(glance(nil)) == Self.height(Self.glance(Self.samples.withApps)))
        #expect(GlanceChromeTests.rects(of: glance(nil), scheme: .light)["needsYou"] == nil)
        let rects = GlanceChromeTests.rects(of: glance(Text(verbatim: "Card")), scheme: .light)
        expectRect(rects, "needsYou", top: 6 + 57)
    }

    /// While nothing is known the header waits with the rows, but never beside something that needs the person: its
    /// sentence says so then, and is known. That is while its card is there, and while the caller says so, as it does
    /// beside the hold prompt.
    @Test func `the header waits only while nothing is known and nothing needs the person`() {
        let shows = { (actors: GlanceActors?, isKnown: Bool, card: Text?) in
            let glance = GlanceView(
                Self.strip, actors: actors, isStatusKnown: isKnown, needsYou: card, heightLimit: .infinity,
                actions: GlanceViewTests.actions
            )
            let rects = GlanceChromeTests.rects(of: glance, scheme: .light)
            #expect((rects["header.sentence"] == nil) == (rects["skeleton.status"] != nil))
            return rects["header.sentence"] != nil
        }
        for heading in GlanceActorsHeading.allCases {
            #expect(!shows(.loading(heading), false, nil))
            #expect(shows(.loading(heading), true, nil))
            #expect(shows(.loading(heading), false, Text(verbatim: "Card")))
        }
        for actors in [nil, Self.samples.empty, Self.samples.unavailable, Self.samples.behind] {
            #expect(shows(actors, false, nil))
        }
    }

    /// A dropdown takes the place of the strip and of the agents.
    @Test func `a dropdown shows no agents`() {
        let rects = GlanceChromeTests.rects(
            of: Self.glance(Self.samples.withApps, limit: .infinity, content: GlanceViewTests.cpu), scheme: .light
        )
        #expect(rects["header.back"] != nil && rects["active"] == nil && rects["online"] == nil)
    }

    // MARK: What is built again

    /// The vitals change each second and the agents seldom do, so the agents are built again only when what they show
    /// changes: over ten seconds, once as a row opens and once as it closes.
    @Test func `the agents are built again only when what they show changes`() {
        let open = [3, 4, 5, 6]
        let shown = { (second: Int) in open.contains(second) ? Self.samples.claudeCodeOpen : Self.samples.withApps }
        let views = (0 ... 10).map { second in
            let model = GlanceVitalsModel(
                status: GlanceSamples.calm.status,
                meter: GlanceSamples.calmMeter,
                tiles: GlanceSamples.tiles,
                now: GlanceSamples.now.addingTimeInterval(Double(second))
            )
            return AnyView(Self.glance(shown(second), limit: .infinity, content: .strip(model)))
        }
        let changed = DropdownRedrawTests.changed(views.count, [(.actors, { AnyHashable(shown($0)) })])
        #expect(changed.count { $0.contains(.actors) } == 2)
        DropdownRedrawTests.check(views, changed: changed)
    }
}
