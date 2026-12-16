// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The detail strip of the row selected in the 4× table (B4: the "Selected event" card under the table; views.md
/// §13.11): the actor's mark and the event's sentence, then its fields in four columns, Who, Tool, Host and First
/// seen, then Sent, Received and Verdict, each a title in `caption` and `ink-3` over its value.
///
/// Every value is drawn as the row carries it (`ActivityDetail`, made by `SightExplain`'s `DetailFields`, and the row's
/// own amounts and verdict): nothing is formatted, joined or decided here. A field with no value is not drawn (a Tool
/// when the actor's own program made the connections, a Host when the address alone named the service); one not known
/// reads the words `SightExplain` gives for it. The sentence is drawn as a 1× line is, in `body` with its lead word and
/// glyph in the notice's color and every name in its style (§12.3), on one line cut at its end; Who, Tool and First
/// seen in `body`, the Host in `data`, cut at its head so its end stays, an amount in `data` (words in `body`, what is
/// not known in `ink-3`), and the verdict's glyph and word in its tone. Every value that can be cut carries its whole
/// plain reading as its help tag. Beside the Verdict's title, "What is this?" opens the copy guide's explanation where
/// it has one that holds for the row (`ActivityText.explanation`). "Add to scope" and "Stop" are not drawn: they act
/// on scopes, which come with M3 (the plan's P7).
///
/// For VoiceOver the strip is one group named "Selected event": the sentence, its plain reading; each field one
/// element, its title, then its value; "What is this?" a button after the Verdict. Nothing animates.
struct ActivityDetailStrip: View {
    let row: ActivityTableRow

    var body: some View {
        let detail = row.detail
        VStack(alignment: .leading, spacing: ActivityLayout.stripGap) {
            HStack(spacing: SightSpacing.space2) {
                ActivityActorMark(actor: detail.sentence.actor)
                    .frameProbe("strip.mark")
                sentence(detail.sentence)
                    .padding(.leading, SightSpacing.space1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ActivityStripGrid {
                ForEach(ActivityStripField.fields(row), id: \.kind) { field in
                    self.field(field)
                }
            }
            .frameProbe("strip.fields")
        }
        .padding(ActivityLayout.stripPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ActivityText.strip)
        .frameProbe("strip")
    }

    /// The event's sentence, as a 1× line draws it: the lead's glyph and word in the notice's color, each name in its
    /// style, on one line cut at its end; one element, its plain reading.
    private func sentence(_ line: ActivityLine) -> some View {
        HStack(spacing: SightSpacing.space1) {
            if line.hasLead, let notice = line.notice {
                Image(systemName: ActivityLead.symbol(notice))
                    .font(ActivityLead.style.font)
                    .foregroundStyle(ActivityLead.color(notice))
                    .accessibilityHidden(true)
                    .frameProbe("strip.lead")
            }
            Text(line.text)
                .sightType(ActivityStyle.sentence)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("strip.sentence")
        }
        .help(line.spoken)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }

    /// A field: its title over its value. The Verdict's title has "What is this?" beside it where the row has one,
    /// read after the field.
    private func field(_ field: ActivityStripField) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: ActivityLayout.fieldGap) {
                Text(verbatim: field.title)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                if field.kind == .verdict,
                   let explanation = ActivityText.explanation(row.verdict, actor: row.actor)
                {
                    ActivityWhatIsThis(explanation: explanation)
                        .accessibilitySortPriority(-1)
                }
            }
            value(field)
                .lineLimit(1)
                .help(field.spoken)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .spoken(ActivitySpoken.stripField(field))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .frameProbe("strip.field.\(field.kind)")
    }

    /// A field's value as drawn.
    @ViewBuilder
    private func value(_ field: ActivityStripField) -> some View {
        let detail = row.detail
        switch field.kind {
        case .who:
            words(detail.who, probe: "who")
        case .tool:
            if let tool = detail.tool {
                words(tool, probe: "tool")
            }
        case .host:
            if let host = detail.host {
                words(host, style: .data, probe: "host")
            }
        case .firstSeen:
            Text(verbatim: detail.firstSeen)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .truncationMode(.tail)
                .frameProbe("strip.value.firstSeen")
        case .sent:
            amount(row.sent, probe: "sent")
        case .received:
            amount(row.received, probe: "received")
        case .verdict:
            let tone = ActivityVerdictTone(row.verdict)
            HStack(spacing: ActivityLayout.fieldGap) {
                if let symbol = tone.symbol {
                    Image(systemName: symbol)
                        .font(ActivityStyle.sentence.font)
                        .accessibilityHidden(true)
                }
                Text(verbatim: row.verdictText)
                    .sightType(.body)
                    .truncationMode(.tail)
            }
            .foregroundStyle(tone.ink)
            .frameProbe("strip.value.verdict")
        }
    }

    /// Words with names, each name in its style: in `body`, or the Host in `data`, cut at its head.
    private func words(_ cell: ActivityCellText, style: ActivityCellText.Style = .body, probe: String) -> some View {
        Text(cell.text)
            .sightType(ActivityStyle.cell(style))
            .foregroundStyle(SightColor.ink)
            .truncationMode(ActivityTableRowView.truncation(style))
            .frameProbe("strip.value.\(probe)")
    }

    /// An amount: a size in `data` and `ink` with tabular figures, words in `body`, what is not known in `ink-3`, as
    /// the table's cell colors them.
    private func amount(_ amount: ActivityAmount, probe: String) -> some View {
        Text(verbatim: amount.text)
            .sightType(amount.kind == .exact ? .data : .body)
            .monospacedDigit()
            .foregroundStyle(ActivityAmountCell.ink(amount.kind))
            .frameProbe("strip.value.\(probe)")
    }
}

/// A field of the detail strip: which it is, its title, and its value as VoiceOver reads it and its help tag says it,
/// the plain reading.
struct ActivityStripField: Hashable {
    /// Which field it is, in B4's order.
    enum Kind: Hashable, CaseIterable {
        case who
        case tool
        case host
        case firstSeen
        case sent
        case received
        case verdict
    }

    let kind: Kind
    let title: String
    let spoken: String

    /// A row's fields in B4's order, Port left out (views.md §13.11): Who, Tool, Host, First seen, Sent, Received and
    /// Verdict, each with its value's plain reading. A field with no value (a Tool or a Host the row has none of) is
    /// left out, never shown empty.
    static func fields(_ row: ActivityTableRow) -> [ActivityStripField] {
        let detail = row.detail
        let all: [ActivityStripField?] = [
            ActivityStripField(kind: .who, title: ActivityText.fieldWho, spoken: detail.who.spoken),
            detail.tool.map { ActivityStripField(kind: .tool, title: ActivityText.fieldTool, spoken: $0.spoken) },
            detail.host.map { ActivityStripField(kind: .host, title: ActivityText.fieldHost, spoken: $0.spoken) },
            ActivityStripField(kind: .firstSeen, title: ActivityText.fieldFirstSeen, spoken: detail.firstSeen),
            ActivityStripField(kind: .sent, title: ActivityText.columnSent, spoken: row.sent.text),
            ActivityStripField(kind: .received, title: ActivityText.columnReceived, spoken: row.received.text),
            ActivityStripField(kind: .verdict, title: ActivityText.columnVerdict, spoken: row.verdictText),
        ]
        return all.compactMap(\.self)
    }
}

/// The strip's fields in rows of `ActivityLayout.stripColumns` columns of one width, `space-6` apart, the rows
/// `space-2` apart, each as high as its tallest field (B4: `grid-template-columns: repeat(4, minmax(0, 1fr))`,
/// `gap: 8px 24px`).
struct ActivityStripGrid: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = rowHeights(subviews, column: ActivityLayout.stripColumn(width: width))
        let gaps = CGFloat(max(0, heights.count - 1)) * SightSpacing.space2
        return CGSize(width: width, height: heights.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let column = ActivityLayout.stripColumn(width: bounds.width)
        let heights = rowHeights(subviews, column: column)
        var top = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let (line, place) = index.quotientAndRemainder(dividingBy: ActivityLayout.stripColumns)
            if place == 0, line > 0 {
                top += heights[line - 1] + SightSpacing.space2
            }
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(place) * (column + SightSpacing.space6), y: top),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: column, height: nil)
            )
        }
    }

    /// Each row's height: its tallest field at the column's width.
    private func rowHeights(_ subviews: Subviews, column: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: ActivityLayout.stripColumns).map { start in
            subviews[start ..< min(start + ActivityLayout.stripColumns, subviews.count)].map {
                $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            }.max() ?? 0
        }
    }
}

/// What "What is this?" says: its name and the words it opens.
struct ActivityExplanation: Hashable {
    /// The button's name, read by VoiceOver and shown as its help tag ("What is New?").
    let name: String
    /// The explanation it opens.
    let text: String
}

/// "What is this?" (B4: `.q`): a question mark in a circle `ActivityLayout.question` across with a `line-strong`
/// outline, in `ink-3`, whose target is `size-hit` (28) as the frame's `.q::before` makes it, though it takes only its
/// circle's room. A click opens the explanation in a popover, in `body` and `ink` on `surface-1`. A button named by
/// the explanation ("What is New?").
struct ActivityWhatIsThis: View {
    let explanation: ActivityExplanation

    @State private var isShown = false

    var body: some View {
        let inset = (SightSize.sizeHit - ActivityLayout.question) / 2
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: "questionmark")
                .font(.system(size: ActivityLayout.questionGlyph, weight: .semibold))
                .foregroundStyle(SightColor.ink3)
                .frame(width: ActivityLayout.question, height: ActivityLayout.question)
                .overlay { Circle().strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width) }
                .frameProbe("strip.question.circle")
                .frame(width: SightSize.sizeHit, height: SightSize.sizeHit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frameProbe("strip.question")
        .padding(-inset)
        .help(explanation.name)
        .accessibilityLabel(explanation.name)
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            Text(verbatim: explanation.text)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .frame(width: ActivityLayout.explanationWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(SightSpacing.space3)
                .presentationBackground(SightColor.surface1)
        }
    }
}
