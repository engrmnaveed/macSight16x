// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// The Now page whole (docs/engineering/views.md §16.4): what is built again as the vitals change each second, how
/// many vitals it draws, and what scrolls.
@MainActor
struct NowViewTests {
    private static let samples = NowSamples.self

    private static func section(_ page: NowPage, second: Int = 0, actions: NowActions) -> NowSectionView {
        let end = GlanceSamples.now.addingTimeInterval(Double(second))
        return NowSectionView(
            page: page,
            tiles: GlanceSamples.tiles,
            window: DateInterval(start: end.addingTimeInterval(-GlanceVitalsModel.sparklineSpan), end: end),
            actions: actions
        )
    }

    /// The vitals change each second and the rest seldom does, so what is between the status and the vitals is built
    /// again only when it changes: over ten seconds, once as a day is read further and once as its list grows.
    @Test func `the agents and the lines are built again only when what they show changes`() {
        let shown = { (second: Int) in
            switch second {
            case ..<3: Self.samples.firstLook
            case ..<7: Self.samples.calm
            default: Self.samples.veryMuch
            }
        }
        let views = (0 ... 10).map { second in
            AnyView(
                Self.section(shown(second), second: second, actions: NowPreviewContent.everything)
                    .environment(\.nowScrolls, false)
            )
        }
        let changed = DropdownRedrawTests.changed(views.count, [(.actors, { AnyHashable(shown($0).content) })])
        #expect(changed.count { $0.contains(.actors) } == 2)
        DropdownRedrawTests.check(views, changed: changed)
    }

    /// The callbacks themselves are not compared, since they are the window's, made once. Whether each is there is:
    /// with it a control comes or goes.
    @Test func `a region is the same only with the same controls`() {
        let region = { (actions: NowActions) in NowRegion(Self.samples.calm.content, actions: actions) }
        let (none, link) = (NowActions(), NowActions(openActivity: {}))
        #expect(region(none) == region(NowActions()) && region(link) == region(NowActions(openActivity: {})))
        #expect(region(none) != region(link))
        #expect(region(link) != region(NowActions(openAgents: {})))
        #expect(region(none) != NowRegion(Self.samples.veryMuch.content, actions: none))
    }

    @Test func `with nothing to show there is no region`() {
        let none = NowActions()
        #expect(NowRegion(.listed(NowDay(actors: NowPageTests.list([]))), actions: none) == nil)
        for page in [Self.samples.loading, Self.samples.empty, Self.samples.unavailable, Self.samples.noAgents] {
            #expect(NowRegion(page.content, actions: none) != nil)
        }
    }

    @Test func `only the first four vitals are drawn`() {
        let disk = GlanceVitalsTile(kind: .disk, content: .single(GlanceSamples.diskFree))
        let shot = NowPreviewContent.Shot(page: Self.samples.calm, tiles: GlanceSamples.tiles + [disk])
        let rects = WindowCheck.rects(of: NowPreviewContent.content(shot))
        #expect(rects["tile.3"] != nil && rects["tile.4"] == nil)
    }

    // MARK: Words are drawn as they are given

    /// Markdown's marks, which a text read as a localized key would lose.
    private static let marked = "**A** _b_ `c`"

    /// The status can hold an observed name, and so can every other line: a name with Markdown in it is drawn with its
    /// marks and is no link, no style and no key.
    @Test(arguments: [
        ("status.sentence", TypeStyle.display), ("status.detail", .body), ("row.0.name", .bodyStrong),
        ("row.0.project", .caption), ("row.0.sentence", .body), ("row.0.places", .caption), ("more.words", .body),
        ("entry.0.sentence", .body), ("empty.words", .body), ("unavailable.words", .body),
    ])
    func `no words are read as Markdown`(part: String, style: TypeStyle) throws {
        let words = Self.marked
        let row = Self.samples.row(
            1, .agent, words, in: words, for: "1 min", line: AgentWords(plain: words), places: words
        )
        let day = NowDay(
            actors: NowPageTests.list([row], more: words),
            lines: Self.samples.lines([ActivitySamples.line(1, .agent, minutesAgo: 1, [.name(words)])])
        )
        let content: NowPage.Content = switch part {
        case "empty.words": .empty(words)
        case "unavailable.words": .unavailable(words)
        default: .listed(day)
        }
        let page = NowPage(status: GlanceStatus(sentence: words, detail: words), content: content)
        let rects = WindowCheck.rects(of: NowPreviewContent.content(NowPreviewContent.Shot(page: page)))
        let alone = Text(verbatim: words).sightType(style).fixedSize().frameProbe("alone")
        let whole = try #require(WindowCheck.rects(of: alone)["alone"]).width
        let drawn = try #require(rects[part], "\(part) is not drawn").width
        #expect(drawn >= whole - 0.5, "\(part) is \(drawn) wide, and with all its marks \(whole) or more")
    }
}
