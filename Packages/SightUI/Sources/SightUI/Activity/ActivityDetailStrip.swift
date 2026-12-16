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
/// reads the words `SightExplain` gives for it. Nothing is cut so that its meaning changes (the lead's rulings F4 and
/// F5): the sentence is drawn as a 1× line is, in `body` with its lead word and glyph in the notice's color and every
/// name in its style (§12.3), wrapping onto as many lines as it needs; Who, Tool, First seen, the amounts and the
/// verdict wrap too; the Host alone stays on one line, cut at its head so its end, which says whose it is, stays, and
/// carries its whole plain reading as its help tag. Who, Tool and First seen are `body`, the Host `data`, an amount
/// `data` (words in `body`, what is not known in `ink-3`), and the verdict's glyph and word in its tone. Beside the
/// Verdict's title, "What is this?" opens the copy guide's explanation where it has one that holds for the row
/// (`ActivityText.explanation`); whether it is open is the window's (`isExplaining`), so Escape closes it first.
/// "Add to scope" and "Stop" are not drawn: they act on scopes, which come with M3 (the plan's P7).
///
/// For VoiceOver the strip is one group named "Selected event": the sentence, one element, its plain reading
/// (`ActivitySpoken.stripSentence`); each field one element, its title, then its value (`ActivitySpoken.stripField`);
/// only the Verdict with "What is this?" is a group, named by its title, of the field and then the button (the lead's
/// ruling F6). Nothing animates.
struct ActivityDetailStrip: View {
    let row: ActivityTableRow
    @Binding var isExplaining: Bool

    @Environment(\.activityTimelineScrolls) private var scrolls

    var body: some View {
        // The strip is as high as it needs, up to `ActivityLayout.stripContentMaximum`; a strip with more to show keeps
        // its sentence and scrolls its fields inside that height, so no word is cut and the smallest window keeps its
        // rows (views.md §13.12).
        ActivityHeightCap(maximum: ActivityLayout.stripContentMaximum) {
            ViewThatFits(in: .vertical) {
                content(scrollsFields: false)
                content(scrollsFields: true)
            }
        }
        .padding(ActivityLayout.stripPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ActivityText.strip)
        .frameProbe("strip")
    }

    /// The mark and the sentence over the fields; the fields in a scroll view when `scrollsFields`.
    private func content(scrollsFields: Bool) -> some View {
        let detail = row.detail
        return VStack(alignment: .leading, spacing: ActivityLayout.stripGap) {
            HStack(alignment: .top, spacing: SightSpacing.space2) {
                ActivityActorMark(actor: detail.sentence.actor)
                    .frameProbe("strip.mark")
                sentence(detail.sentence)
                    .padding(.leading, SightSpacing.space1)
                    .frame(maxWidth: .infinity, minHeight: ActivityLayout.tile, alignment: .leading)
            }
            if scrollsFields, scrolls {
                ScrollView(.vertical) {
                    fields
                }
                .scrollBounceBehavior(.basedOnSize)
                .frameProbe("strip.scroll")
            } else if scrollsFields {
                // Where nothing scrolls (a preview, a frame check: `activityTimelineScrolls`), the fields are drawn
                // from the top and cut at the strip's bottom, as a scroll view drawn at its first position would show
                // them. Its ideal height is none, as a scroll view's is, so that it is the variant that fits where
                // the whole fields do not; it takes the room it is offered.
                fields
                    .frame(minHeight: 0, idealHeight: 0, maxHeight: .infinity, alignment: .top)
                    .clipped()
                    .frameProbe("strip.scroll")
            } else {
                fields
            }
        }
    }

    /// The fields in their columns.
    private var fields: some View {
        ActivityStripGrid {
            ForEach(ActivityStripField.fields(row), id: \.kind) { field in
                self.field(field)
            }
        }
        .frameProbe("strip.fields")
    }

    /// The event's sentence, as a 1× line draws it: the lead's glyph and word in the notice's color, each name in its
    /// style, wrapping, never cut; one element, its plain reading.
    private func sentence(_ line: ActivityLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space1) {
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
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("strip.sentence")
        }
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.stripSentence(line))
    }

    /// A field: its title over its value, one element; the Verdict with "What is this?" a group of the field and then
    /// the button.
    @ViewBuilder
    private func field(_ field: ActivityStripField) -> some View {
        if field.kind == .verdict, let explanation = ActivityText.explanation(row.verdict, actor: row.actor) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: ActivityLayout.fieldGap) {
                    title(field)
                        .accessibilityHidden(true)
                    ActivityWhatIsThis(explanation: explanation, isShown: $isExplaining)
                        .accessibilitySortPriority(-1)
                }
                value(field)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .spoken(ActivitySpoken.stripField(field))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(field.title)
            .frameProbe("strip.field.\(field.kind)")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                title(field)
                value(field)
                    .helpTag(field.help)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .spoken(ActivitySpoken.stripField(field))
            .frameProbe("strip.field.\(field.kind)")
        }
    }

    private func title(_ field: ActivityStripField) -> some View {
        Text(verbatim: field.title)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
    }

    /// A field's value as drawn, wrapping where it does not fit, but for the Host.
    @ViewBuilder
    private func value(_ field: ActivityStripField) -> some View {
        let detail = row.detail
        switch field.kind {
        case .who:
            words(detail.who, probe: "who")
        case .account: accountValue
        case .port: portValue
        case .tool: toolValue
        case .host: hostValue
        case .firstSeen: firstSeenValue
        case .sent:
            amount(row.sent, probe: "sent")
        case .received:
            amount(row.received, probe: "received")
        case .verdict:
            verdictValue
        }
    }

    /// The Account: whose account the program runs as, for another account's, in `body`, wrapping.
    @ViewBuilder
    private var accountValue: some View {
        if let account = row.detail.account {
            words(account, probe: "account")
        }
    }

    /// The Tool: the program that made the connections, in `body`, wrapping.
    @ViewBuilder
    private var toolValue: some View {
        if let tool = row.detail.tool {
            words(tool, probe: "tool")
        }
    }

    /// The Host: the address or host in `data`, on one line, cut at its head so that its end stays.
    @ViewBuilder
    private var hostValue: some View {
        if let host = row.detail.host {
            Text(host.text)
                .sightType(ActivityStyle.cell(.data))
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(ActivityTableRowView.truncation(.data))
                .frameProbe("strip.value.host")
        }
    }

    /// The Port: its digits in `data` with tabular figures, on one line.
    @ViewBuilder
    private var portValue: some View {
        if let port = row.detail.port {
            Text(verbatim: port)
                .sightType(ActivityStyle.cell(.data))
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .monospacedDigit()
                .frameProbe("strip.value.port")
        }
    }

    /// First seen: "New · first seen 9:26 AM" and the like, in `body`, wrapping.
    @ViewBuilder
    private var firstSeenValue: some View {
        if let firstSeen = row.detail.firstSeen {
            Text(verbatim: firstSeen)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("strip.value.firstSeen")
        }
    }

    /// The verdict's glyph and word in its tone.
    private var verdictValue: some View {
        let tone = ActivityVerdictTone(row.verdict)
        return HStack(alignment: .firstTextBaseline, spacing: ActivityLayout.fieldGap) {
            if let symbol = tone.symbol {
                Image(systemName: symbol)
                    .font(ActivityStyle.sentence.font)
                    .accessibilityHidden(true)
            }
            Text(verbatim: row.verdictText)
                .sightType(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tone.ink)
        .frameProbe("strip.value.verdict")
    }

    /// Words with names, each name in its style, in `body`, wrapping.
    private func words(_ cell: ActivityCellText, probe: String) -> some View {
        Text(cell.text)
            .sightType(ActivityStyle.cell(.body))
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("strip.value.\(probe)")
    }

    /// An amount: a size in `data` and `ink` with tabular figures, words in `body`, what is not known in `ink-3`, as
    /// the table's cell colors them; wrapping.
    private func amount(_ amount: ActivityAmount, probe: String) -> some View {
        Text(verbatim: amount.text)
            .sightType(amount.kind == .exact ? .data : .body)
            .monospacedDigit()
            .foregroundStyle(ActivityAmountCell.ink(amount.kind))
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("strip.value.\(probe)")
    }
}

/// A field of the detail strip: which it is, its title, and its value as VoiceOver reads it and its help tag says it,
/// the plain reading.
struct ActivityStripField: Hashable {
    /// Which field it is, in B4's order, with Account, which B4 does not draw, after Who.
    enum Kind: Hashable, CaseIterable {
        case who
        case account
        case tool
        case host
        case port
        case firstSeen
        case sent
        case received
        case verdict
    }

    let kind: Kind
    let title: String
    let spoken: String

    /// The field's help tag: the Host's whole plain reading, since the Host alone is cut (at its head); none for any
    /// other field, which wraps and is never cut, so that VoiceOver hears no value twice (the lead's ruling F6).
    var help: String? {
        kind == .host ? spoken : nil
    }

    /// A row's fields in B4's order (views.md §13.11, §13.12): Who, Account, Tool, Host, Port, First seen, Sent,
    /// Received and Verdict, each with its value's plain reading. A field with no value is left out, never shown empty:
    /// an Account that is the person's own, a Tool or a Host the row has none of, a Port that is not known, and for an
    /// event that is not a connection everything but Who, which has no First seen, no amounts and no verdict to say.
    static func fields(_ row: ActivityTableRow) -> [ActivityStripField] {
        let detail = row.detail
        let who = ActivityStripField(kind: .who, title: ActivityText.fieldWho, spoken: detail.who.spoken)
        guard row.isConnection else { return [who] }
        let all: [ActivityStripField?] = [
            who,
            detail.account.map {
                ActivityStripField(kind: .account, title: ActivityText.fieldAccount, spoken: $0.spoken)
            },
            detail.tool.map { ActivityStripField(kind: .tool, title: ActivityText.fieldTool, spoken: $0.spoken) },
            detail.host.map { ActivityStripField(kind: .host, title: ActivityText.fieldHost, spoken: $0.spoken) },
            detail.port.map { ActivityStripField(kind: .port, title: ActivityText.fieldPort, spoken: $0) },
            detail.firstSeen.map {
                ActivityStripField(kind: .firstSeen, title: ActivityText.fieldFirstSeen, spoken: $0)
            },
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

/// "What is this?" (B4: `.q`): a question mark in a circle `ActivityLayout.question` across with a `line-strong`
/// outline, in `ink-3`, whose target is `size-hit` (28) as the frame's `.q::before` makes it, though it takes only its
/// circle's room. A click opens the explanation in a popover, in `body` and `ink` on `surface-1`, and a click again
/// closes it; whether it is open is the window's (`isShown`), so that Escape closes it before it clears the selection.
/// A button named by the explanation ("What is New?").
struct ActivityWhatIsThis: View {
    let explanation: ActivityExplanation
    @Binding var isShown: Bool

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
