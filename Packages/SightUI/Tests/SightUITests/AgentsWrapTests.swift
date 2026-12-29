// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A figure is never cut (views.md §2; the lead's ruling G6 on the review): the state line under the name and the
/// totals in the middle cell wrap onto a second line where they do not fit, and the row is as tall as its tallest
/// cell. Each is drawn as tall as the same words with no limit at their width, at the first window, at the narrowest
/// window that keeps every column and at the smallest, where the name's column is at its least (196) and the middle
/// cell's at its least (180) with the scope and Pause given.
@MainActor
struct AgentsWrapTests {
    /// The content area of the first window (1180), of a window 964 wide, where a card with a scope and Pause has every
    /// column at its least, and of the smallest (960).
    nonisolated static let windows = [
        CGSize(width: 972, height: 708), CGSize(width: 756, height: 708), CGSize(width: 752, height: 548),
    ]

    static let state = "Idle 1 h 22 min · active 10 h 35 min today"
    static let totals = "143 services, 12 new · sent 1,023.4 MB"

    /// A row with a long state and long totals, with a project, and a bot with the same and no project.
    static var page: AgentsPage {
        let scope = AgentsSamples.scope("Coding agent scope", "11 services allowed")
        let agent = AgentsSamples.row(
            1, .agent, "Codex", state: state, project: "infra-scripts", totals: totals, scope: scope
        )
        let bot = AgentsSamples.row(2, .bot, "OpenClaw", state: state, totals: totals, scope: scope)
        return .list(AgentsList(status: "s", agents: [agent], bots: [bot]))
    }

    /// The height a text takes at a width with no limit on its lines.
    static func height(of text: String, _ style: TypeStyle, width: CGFloat) -> CGFloat {
        let view = Text(verbatim: text)
            .sightType(style)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("text")
        return WindowCheck.rects(of: view)["text"]?.height ?? 0
    }

    private func rects(_ size: CGSize) -> [String: CGRect] {
        let content = AgentsPreviewContent.content(Self.page, size: size, actions: AgentsPreviewContent.everything)
        return WindowCheck.rects(of: content)
    }

    /// A part of a row, the words it shows and the type they are set in.
    struct Part {
        let name: String
        let text: String
        let style: TypeStyle
    }

    @Test(arguments: windows)
    func `a state line and a totals line are as tall as the same words with no limit`(size: CGSize) throws {
        let rects = rects(size)
        let parts = [
            Part(name: "row.0.state", text: Self.state, style: .caption),
            Part(name: "row.0.middle.1", text: Self.totals, style: .caption),
            Part(name: "row.1.state", text: Self.state, style: .caption),
            Part(name: "row.1.middle.0", text: Self.totals, style: .body),
        ]
        for part in parts {
            let drawn = try #require(rects[part.name], "\(part.name) was not drawn")
            let unlimited = Self.height(of: part.text, part.style, width: drawn.width)
            #expect(abs(drawn.height - unlimited) <= 0.5, "\(part.name) is \(drawn.height), it needs \(unlimited)")
        }
    }

    /// At the window that holds a card's columns at their least the words do not fit on one line, so the wrap is what
    /// keeps them whole: the drawn text is two lines, and its row is as tall as its tallest cell, 8 more, and at
    /// least 44.
    @Test func `where the words do not fit the row grows to hold the second line`() throws {
        let rects = rects(Self.windows[1])
        let first = try #require(rects["row.0"])
        let title = try #require(rects["row.0.title"])
        let variant = AgentsLayout.Variant(hasScope: true, hasSparkline: false, hasPause: true)
        let columns = AgentsLayout.columns(width: first.width - 2 * AgentsLayout.rowPadding, variant)
        #expect(abs(title.width - columns.title) <= 0.5 && columns.title == AgentsLayout.titleMinimum)
        for name in ["row.0.state", "row.0.middle.1"] {
            let drawn = try #require(rects[name])
            #expect(drawn.height > TypeStyle.caption.lineHeight + 0.5, "\(name) wraps onto a second line")
        }
        for place in 0 ... 1 {
            let row = try #require(rects["row.\(place)"])
            let titleHeight = try #require(rects["row.\(place).title"]).height
            let middleHeight = try #require(rects["row.\(place).middle"]).height
            let expected = max(SightSize.sizeRow2, max(titleHeight, middleHeight) + 2 * AgentsLayout.rowVertical)
            #expect(abs(row.height - expected) <= 0.5)
            #expect(row.height > SightSize.sizeRow2, "taller than 44, with the second line")
        }
        // The name's 18, the state's two lines of 14, and `space-1` above and below: 54 (views.md §14.4).
        expectRect(rects, "row.0", height: 54)
        // A name is cut, not wrapped: its line stays one line.
        let name = try #require(rects["row.0.name"])
        #expect(name.height <= TypeStyle.bodyStrong.lineHeight + 0.5)
    }

    /// Why a browser's session counts no places is a sentence, longer than any figure: it stands under the count, whole
    /// at every window, and the row is as tall as it needs.
    @Test(arguments: windows)
    func `why a row counts no places is whole under the count`(size: CGSize) throws {
        let page = AgentsPage.list(AgentsSamples.listWithBrowsers)
        let rects = WindowCheck.rects(of: AgentsPreviewContent.content(page, size: size))
        let why = AgentsSamples.browserWhy.spoken
        for (row, line) in [(1, 2), (2, 1)] {
            let count = try #require(rects["row.\(row).middle.\(line - 1)"])
            let drawn = try #require(rects["row.\(row).middle.\(line)"])
            #expect(abs(drawn.minX - count.minX) <= 0.5 && abs(drawn.minY - count.maxY) <= 0.5)
            #expect(drawn.height >= Self.height(of: why, .caption, width: drawn.width) - 0.5)
            let middle = try #require(rects["row.\(row).middle"])
            let whole = try #require(rects["row.\(row)"])
            #expect(abs(whole.height - max(SightSize.sizeRow2, middle.height + 2 * AgentsLayout.rowVertical)) <= 0.5)
        }
        // The row over them has no such line, and stays as it was.
        #expect(rects["row.0.middle.2"] == nil)
        expectRect(rects, "row.0", height: 44)
        let last = try #require(rects["row.2.middle.2"], "the exposure is under the reason")
        let reason = try #require(rects["row.2.middle.1"])
        #expect(abs(last.minY - reason.maxY) <= 0.5)
    }

    /// Where an agent works is names, so the line is cut and never wraps, and what it runs inside makes no row taller.
    @Test(arguments: windows)
    func `the app an agent runs inside stays on the project's line`(size: CGSize) throws {
        let long = AgentRow(
            id: AgentRow.Identity(3),
            kind: .agent,
            name: AgentsSamples.name("Claude Code"),
            state: AgentsSamples.plain("Working for 50 min"),
            project: AgentsSamples.place("storefront-web", inside: String(repeating: "Example ", count: 40)),
            totals: AgentsSamples.plain("6 services")
        )
        let page = AgentsPage.list(AgentsList(status: "s", agents: [AgentsSamples.inTerminal, long]))
        let rects = WindowCheck.rects(of: AgentsPreviewContent.content(page, size: size))
        for row in 0 ... 1 {
            let line = try #require(rects["row.\(row).middle.0"])
            let middle = try #require(rects["row.\(row).middle"])
            #expect(abs(line.height - TypeStyle.body.lineHeight) <= 0.5 && line.maxX <= middle.maxX + 0.5)
            expectRect(rects, "row.\(row)", height: 44)
        }
    }

    @Test func `a row whose words fit is 44, as before`() {
        let rects = WindowCheck.rects(of: AgentsPreviewContent.content(.list(AgentsSamples.list)))
        for place in 0 ..< 3 {
            expectRect(rects, "row.\(place)", height: 44)
        }
    }
}
