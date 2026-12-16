// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The selected row and its detail strip (B4; views.md §13.11), drawn whole with no height limit: the strip under the
/// card, its sentence and fields in B4's places, each value exactly the row's, a field with no value left out, the
/// selected row on `accent-soft`, and "What is this?" only where it has words that hold. The numbers are B4's:
/// `.view`'s 12 between the cards; the strip's `padding: 12px 12px 12px 16px`, its 8 and 4 before the sentence, its
/// 10 before the fields, and its `repeat(4, minmax(0, 1fr))` with `gap: 8px 24px`; `.q`'s 16 and its 28 target.
@MainActor
struct ActivityDetailStripTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    /// The content area at a window's size, with B4's selected row selected.
    static func content(
        _ timeline: ActivityTimeline = ActivityTableSamples.timeline,
        selection: ActivityLine.Identity? = ActivityTableSamples.selected,
        size: CGSize = ActivityPreviewContent.first
    ) -> some View {
        ActivityPreviewContent.content(.timeline(timeline), depth: .detail, size: size, selection: selection)
    }

    nonisolated static var minimum: CGSize {
        WindowLayout.detailSize(window: WindowLayout.minimumSize)
    }

    /// The content area at the first window and at the smallest.
    nonisolated static let sizes = [WindowLayout.detailSize(window: WindowLayout.firstSize), minimum]

    /// The sample rows up to the selected one and a row past it, no gap: what fits the smallest window's height above
    /// the strip, where the app would scroll the rest.
    static let fewer = ActivityTimeline(
        lines: [], rows: Array(ActivityTableSamples.rows.prefix(7)), now: ActivitySamples.now, depth: .detail
    )

    static func selectedRow() throws -> ActivityTableRow {
        try #require(ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected })
    }

    // MARK: Sizes

    @Test func `the strip's sizes that are not tokens are the frame's`() {
        #expect(ActivityLayout.stripGap == 10) // B4: gap 10px
        #expect(ActivityLayout.stripColumns == 4) // B4: repeat(4, …)
        #expect(ActivityLayout.question == 16 && ActivityLayout.questionGlyph == 10) // .q
        #expect(ActivityLayout.fieldGap == 6) // B4: gap 6px
        #expect(SightSize.sizeHit == 28) // .q::before, inset -6
        #expect(ActivityLayout.explanationWidth == 280) // a proposal: no frame draws it
        let padding = ActivityLayout.stripPadding
        #expect([padding.top, padding.leading, padding.bottom, padding.trailing] == [12, 16, 12, 12])
        #expect(ActivityLayout.aroundStrip.top == 12 && ActivityLayout.aboveStrip.bottom == 0)
        #expect(ActivityLayout.stripColumn(width: 676) == 151)
    }

    // MARK: Geometry

    /// With nothing selected there is no strip, and the card keeps the content's insets below it.
    @Test func `with nothing selected there is no strip`() {
        let rects = WindowCheck.rects(of: Self.content(selection: nil))
        #expect(rects["strip"] == nil && rects["strip.fields"] == nil)
    }

    @Test(arguments: sizes)
    func `the strip is under the card, as wide, with the sentence over four columns of fields`(size: CGSize) throws {
        let timeline = size == Self.minimum ? Self.fewer : ActivityTableSamples.timeline
        let rects = WindowCheck.rects(of: Self.content(timeline, size: size))
        let content = try #require(rects["content"])
        let whole = try #require(rects["strip"])
        #expect(whole.maxY <= content.maxY, "the strip is inside the window")
        let card = try #require(rects["card"])
        expectRect(rects, "strip", left: card.minX, top: card.maxY + 12, width: card.width)
        let strip = try #require(rects["strip"])
        expectRect(rects, "strip.mark", left: strip.minX + 16, top: strip.minY + 12, width: 20, height: 20)
        let mark = try #require(rects["strip.mark"])
        expectRect(rects, "strip.lead", left: mark.maxX + 8 + 4)
        let lead = try #require(rects["strip.lead"])
        expectRect(rects, "strip.sentence", left: lead.maxX + 4)
        let sentence = try #require(rects["strip.sentence"])
        #expect(sentence.maxX <= strip.maxX - 12 + 0.5, "the sentence stays inside the strip, cut at its end")
        #expect(abs(sentence.midY - mark.midY) <= 0.5)
        let fields = try #require(rects["strip.fields"])
        expectRect(rects, "strip.fields", left: strip.minX + 16, top: mark.maxY + 10, width: strip.width - 28)
        let column = ActivityLayout.stripColumn(width: fields.width)
        let order = try ActivityStripField.fields(Self.selectedRow()).map(\.kind)
        #expect(order == [.who, .tool, .host, .firstSeen, .sent, .received, .verdict])
        let firstLine = try #require(rects["strip.field.who"])
        for (place, kind) in order.enumerated() {
            let (line, slot) = place.quotientAndRemainder(dividingBy: 4)
            let top = line == 0 ? fields.minY : firstLine.maxY + 8
            expectRect(rects, "strip.field.\(kind)", left: fields.minX + CGFloat(slot) * (column + 24), top: top)
            let drawn = try #require(rects["strip.field.\(kind)"])
            #expect(drawn.width <= column + 0.5, "\(kind) stays in its column")
        }
        expectRect(rects, "strip", height: fields.maxY + 12 - strip.minY)
    }

    /// A title over its value: `caption`'s 14, then the value's line, `body`'s or `data`'s 18.
    @Test func `each field is its title over its value`() throws {
        let rects = WindowCheck.rects(of: Self.content())
        for name in ["who", "tool", "host", "firstSeen", "sent", "received"] {
            let field = try #require(rects["strip.field.\(name)"], "\(name)")
            expectRect(rects, "strip.value.\(name)", left: field.minX, top: field.minY + 14, height: 18)
        }
        // The Verdict's title row is as high as its "What is this?" circle, 16, as B4's flex row is.
        let verdict = try #require(rects["strip.field.verdict"])
        expectRect(rects, "strip.value.verdict", left: verdict.minX, top: verdict.minY + 16)
    }

    /// "What is this?" is a circle 16 across, 6 after the Verdict's title, whose target is 28 around it (the plan's
    /// accessibility list: a 28 pt target).
    @Test func `the question mark is a circle of 16 with a target of 28`() throws {
        let rects = WindowCheck.rects(of: Self.content())
        let circle = try #require(rects["strip.question.circle"])
        expectRect(rects, "strip.question.circle", width: 16, height: 16)
        expectRect(rects, "strip.question", left: circle.minX - 6, top: circle.minY - 6, width: 28, height: 28)
        let verdict = try #require(rects["strip.field.verdict"])
        #expect(abs(circle.minY - verdict.minY) <= 0.5, "the title row is the circle's height")
    }

    /// The selection clears when its row is no longer shown, so no strip is drawn for a row a chip leaves out, or for
    /// one the page no longer has.
    @Test func `no strip for a row that is not shown`() {
        let table = ActivityTableView(
            ActivityTableSamples.timeline,
            filter: .heldAndStopped,
            sort: .constant(.newestFirst),
            selection: .constant(ActivityTableSamples.selected)
        ).environment(\.activityTimelineScrolls, false).frame(width: ActivityPreviewContent.first.width)
        #expect(WindowCheck.rects(of: table)["strip"] == nil, "the chip leaves the row out")
        let gone = WindowCheck.rects(of: Self.content(selection: ActivityLine.Identity(4000)))
        #expect(gone["strip"] == nil, "the page no longer has the row")
        #expect(gone["card"] != nil)
    }

    /// The selection survives a sort: the same row is selected, wherever it is drawn.
    @Test func `the selection survives a sort`() {
        let sorted = ActivityTableView(
            ActivityTableSamples.timeline,
            sort: .constant(ActivitySort(column: .verdict, isAscending: false)),
            selection: .constant(ActivityTableSamples.selected)
        ).environment(\.activityTimelineScrolls, false).frame(width: ActivityPreviewContent.first.width)
        let rects = WindowCheck.rects(of: sorted)
        #expect(rects["strip"] != nil)
        let newest = WindowCheck.rects(of: Self.content())
        let id = "row.id.\(ActivityTableSamples.selected.rawValue)"
        let place = { (rects: [String: CGRect]) in (0 ..< 20).first { rects["row.\($0)"] == rects[id] } }
        #expect(place(rects) != nil && place(newest) != nil)
        #expect(place(rects) != place(newest), "drawn elsewhere, still selected")
    }

    /// A long host in the strip is cut at its head, so its end, which says whose it is, stays (as the table's is).
    @Test func `a long host in the strip stays in its column`() throws {
        let host = "accounts.google.com.verify-login.example"
        var sample = try Self.selectedRow()
        sample = ActivityTableRow(
            id: sample.id, actor: sample.actor, time: sample.time, notice: sample.notice, who: sample.who,
            what: sample.what, destination: sample.destination, destinationDetail: sample.destinationDetail,
            sent: sample.sent, received: sample.received, verdict: sample.verdict, verdictText: sample.verdictText,
            detail: ActivityDetail(
                sentence: sample.detail.sentence, who: sample.detail.who, tool: sample.detail.tool,
                host: ActivityTableSamples.cell([.name(host)], style: .data), firstSeen: sample.detail.firstSeen
            )
        )
        let timeline = ActivityTimeline(lines: [], rows: [sample], now: ActivitySamples.now, depth: .detail)
        let rects = WindowCheck.rects(of: Self.content(timeline, size: Self.minimum))
        let field = try #require(rects["strip.field.host"])
        let value = try #require(rects["strip.value.host"])
        #expect(value.width <= field.width + 0.5 && value.maxX <= field.maxX + 0.5)
        #expect(ActivityTableRowView.truncation(.data) == .head)
    }

    // MARK: Fills

    private func render(
        _ content: some View,
        scheme: ColorScheme
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        try (WindowCheck.pixels(of: content, scheme: scheme), WindowCheck.rects(of: content, scheme: scheme))
    }

    /// The selected row on `accent-soft` (B4: `.tr.sel`), its agent's tile on `surface-1` and its host in `ink-2`; the
    /// other rows on `surface-1`.
    @Test(arguments: schemes)
    func `the selected row is accent-soft, its tile surface-1 and its host ink-2`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(Self.content(), scheme: scheme)
        let selected = try #require(rects["row.id.\(ActivityTableSamples.selected.rawValue)"])
        let place = try #require((0 ..< 20).first { rects["row.\($0)"] == selected })
        let destination = try #require(rects["row.\(place).destination"])
        let fill = CGPoint(x: destination.maxX + 4, y: selected.minY + 3)
        expectFill(pixels, at: fill, rgba(.accentSoft, scheme), "the selected row's fill")
        let mark = try #require(rects["row.\(place).mark"])
        expectFill(pixels, at: CGPoint(x: mark.minX + 3, y: mark.midY), rgba(.surface1, scheme), "the tile")
        let host = try #require(rects["row.\(place).host"])
        let inked = mostInked(pixels, in: host, background: rgba(.accentSoft, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), "the host")
        let other = try #require(rects["row.0"])
        let otherDestination = try #require(rects["row.0.destination"])
        expectFill(
            pixels, at: CGPoint(x: otherDestination.maxX + 4, y: other.minY + 3), rgba(.surface1, scheme), "unselected"
        )
        let otherMark = try #require(rects["row.0.mark"])
        expectFill(pixels, at: CGPoint(x: otherMark.minX + 3, y: otherMark.midY), rgba(.accentSoft, scheme), "a tile")
    }

    /// The strip is a card on `surface-1`; its titles are `ink-3`, its words `ink`, its verdict and lead in `notice`,
    /// and "What is this?" a `line-strong` circle with its mark in `ink-3`.
    @Test(arguments: schemes)
    func `the strip's fills and inks are the tokens'`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(Self.content(), scheme: scheme)
        let background = rgba(.surface1, scheme)
        let strip = try #require(rects["strip"])
        let fields = try #require(rects["strip.fields"])
        expectFill(pixels, at: CGPoint(x: strip.maxX - 6, y: strip.midY), background, "the strip's fill")
        for (name, token) in [
            ("strip.value.who", ColorToken.ink), ("strip.value.host", .ink), ("strip.value.firstSeen", .ink),
            ("strip.value.sent", .ink), ("strip.value.verdict", .notice), ("strip.lead", .notice),
            ("strip.sentence", .ink),
        ] {
            let inked = try mostInked(pixels, in: #require(rects[name], "\(name)"), background: background)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(token, scheme), name)
        }
        let who = try #require(rects["strip.field.who"])
        let titleRect = CGRect(x: who.minX, y: who.minY, width: 20, height: 14)
        let title = mostInked(pixels, in: titleRect, background: background)
        expectPixel(pixels, column: title.column, row: title.row, rgba(.ink3, scheme), "a field's title")
        let circle = try #require(rects["strip.question.circle"])
        expectPixel(
            pixels, column: Int(circle.midX * 2), row: Int(circle.minY * 2), over(.lineStrong, .surface1, scheme),
            "the circle"
        )
        #expect(fields.minY > strip.minY)
    }
}

/// The strip's words and what VoiceOver reads (views.md §13.11).
struct ActivityDetailStripWordsTests {
    /// Each field reads its title, then its value, the plain reading; in B4's order, Port left out.
    @Test func `the fields read their titles and the row's own values`() throws {
        let row = try #require(ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected })
        let spoken = ActivityStripField.fields(row).map(ActivitySpoken.stripField)
        #expect(spoken == [
            SpokenElement(label: "Who", value: "Claude Code · acme-api"),
            SpokenElement(label: "Tool", value: "npx"),
            SpokenElement(label: "Host", value: "telemetry.toolchain.example"),
            SpokenElement(label: "First seen", value: "New · first seen 9:26\u{202F}AM"),
            SpokenElement(label: "Sent", value: "8.0 KB"),
            SpokenElement(label: "Received", value: "2.0 KB"),
            SpokenElement(label: "Verdict", value: "New"),
        ])
    }

    /// A field with no value is left out, never drawn empty: a Tool when the actor's own program made the connections,
    /// a Host when the address alone named the service. Who, First seen and the row's own cells are always there.
    @Test func `a field with no value is left out`() throws {
        let row = try #require(ActivityTableSamples.rows.first { $0.detail.tool == nil })
        let kinds = ActivityStripField.fields(row).map(\.kind)
        #expect(kinds == [.who, .host, .firstSeen, .sent, .received, .verdict])
        let bare = ActivityTableRow(
            id: row.id, actor: row.actor, time: row.time, notice: row.notice, who: row.who, what: row.what,
            destination: row.destination, destinationDetail: nil, sent: row.sent, received: row.received,
            verdict: row.verdict, verdictText: row.verdictText,
            detail: ActivityDetail(
                sentence: row.detail.sentence, who: row.detail.who, tool: nil, host: nil, firstSeen: "Not known"
            )
        )
        #expect(ActivityStripField.fields(bare).map(\.kind) == [.who, .firstSeen, .sent, .received, .verdict])
        #expect(ActivityStripField.fields(bare).first { $0.kind == .firstSeen }?.spoken == "Not known")
    }

    /// The values are the row's plain readings, never its styled ones: a name of more than one word is quoted there.
    @Test func `the fields read the plain readings`() throws {
        let row = try #require(ActivityTableSamples.rows.first)
        let quoted = "\u{201C}Zed Bob\u{201D} · acme-api"
        let detail = ActivityDetail(
            sentence: row.detail.sentence,
            who: ActivityCellText(text: "Zed Bob · acme-api", names: [0 ..< 7, 10 ..< 18], spoken: quoted),
            tool: nil, host: nil, firstSeen: "Seen before"
        )
        let marked = ActivityTableRow(
            id: row.id, actor: row.actor, time: row.time, notice: row.notice, who: row.who, what: row.what,
            destination: row.destination, destinationDetail: nil, sent: row.sent, received: row.received,
            verdict: row.verdict, verdictText: row.verdictText, detail: detail
        )
        #expect(ActivityStripField.fields(marked).first?.spoken == quoted)
    }

    /// Only the Host, the one value cut, carries a help tag, so no other value is heard a second time as a help tag;
    /// each field is read with no hint (the lead's ruling F6).
    @Test func `only the Host has a help tag, and no field a hint`() throws {
        let row = try #require(ActivityTableSamples.rows.first { $0.id == ActivityTableSamples.selected })
        for field in ActivityStripField.fields(row) {
            #expect(field.help == (field.kind == .host ? "telemetry.toolchain.example" : nil), "\(field.kind)")
            #expect(ActivitySpoken.stripField(field).hint == nil)
        }
    }

    /// The strip's sentence is read as its plain reading, never the styled one (the review's mutation U16): a name of
    /// more than one word is quoted there, and the lead word is a word.
    @Test func `the strip's sentence reads the plain reading`() {
        let quoted = "New: \u{201C}Zed Bob\u{201D} talked to GitHub for the first time."
        let line = ActivityLine(
            id: .init(1), actor: .agent, text: "New: Zed Bob talked to GitHub for the first time.",
            names: [5 ..< 12, 23 ..< 29], spoken: quoted, time: ActivitySamples.now, lead: 0 ..< 4, notice: .new
        )
        #expect(ActivitySpoken.stripSentence(line) == SpokenElement(label: quoted))
        #expect(ActivitySpoken.stripSentence(line).label != String(line.text.characters))
    }

    /// A row is a button, and says it is selected while it is.
    @Test func `a row is a button that says when it is selected`() {
        #expect(ActivitySpoken.rowTraits(isSelected: false) == .isButton)
        #expect(ActivitySpoken.rowTraits(isSelected: true) == [.isButton, .isSelected])
    }

    /// "What is this?" only where the guide has words that hold for the row: New, of an agent's row. A bot is called a
    /// bot (copy guide §2), so the guide's "this agent" does not hold for one; its words are the owner's.
    @Test func `the explanation has words only where they hold`() {
        let new = ActivityText.explanation(.new, actor: .agent)
        #expect(new?.name == "What is New?")
        #expect(new?.text == "The first time this agent has contacted this service. New isn't bad. It's worth a look.")
        #expect(ActivityText.explanation(.new, actor: .bot) == nil, "a bot is not called an agent")
        #expect(ActivityText.explanation(.new, actor: .other) == nil, "an app is not an agent")
        #expect(ActivityText.explanation(.new, actor: .system) == nil)
        for verdict in ActivityTableRow.Verdict.allCases where verdict != .new {
            #expect(ActivityText.explanation(verdict, actor: .agent) == nil, "\(verdict)")
        }
    }

    /// The strip's fixed words: B4's.
    @Test func `the strip's words are B4's`() {
        #expect(ActivityText.strip == "Selected event")
        #expect([ActivityText.fieldWho, ActivityText.fieldTool, ActivityText.fieldHost, ActivityText.fieldFirstSeen]
            == ["Who", "Tool", "Host", "First seen"])
    }
}
