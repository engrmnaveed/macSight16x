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
    /// The height the table view is given under the chips and the Offline notice, which the strip's cap is made from.
    let available: CGFloat
    @Binding var isExplaining: Bool

    @Environment(\.activityTimelineScrolls) private var scrolls

    /// How much of the strip scrolls: none, only the fields under a sentence that stays whole, or the sentence and the
    /// fields together.
    private enum Scroll {
        case none
        case fields
        case all
    }

    var body: some View {
        // The strip is as high as it needs, up to `ActivityLayout.stripContentMaximum(available:)`. Past it the fields
        // scroll under a sentence that stays whole; once the sentence alone passes what the cap leaves (the room for
        // one row of the fields), the whole strip scrolls, so that nothing is cut, nothing is drawn over a row or over
        // the strip's own fields, and the window keeps its rows (views.md §13.12).
        ActivityHeightCap(maximum: ActivityLayout.stripContentMaximum(available: available)) {
            ViewThatFits(in: .vertical) {
                content(.none)
                content(.fields)
                content(.all)
            }
        }
        .padding(ActivityLayout.stripPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ActivityText.strip)
        .frameProbe("strip")
    }

    /// The mark and the sentence over the fields, with what `scroll` says scrolling.
    @ViewBuilder
    private func content(_ scroll: Scroll) -> some View {
        switch scroll {
        case .none:
            whole
        case .fields:
            VStack(alignment: .leading, spacing: ActivityLayout.stripGap) {
                header
                scrolling(fields, leaving: ActivityLayout.stripFieldRow)
            }
        case .all:
            scrolling(whole, leaving: 0)
        }
    }

    /// The mark and the sentence over the fields, none of it scrolling.
    private var whole: some View {
        VStack(alignment: .leading, spacing: ActivityLayout.stripGap) {
            header
            fields
        }
    }

    /// The actor's mark and the sentence, as high as the sentence is: a stack that shares its room with a scroll view
    /// would otherwise squeeze it below its text, which keeps its height and is drawn over what is above and below it.
    private var header: some View {
        let detail = row.detail
        return HStack(alignment: .top, spacing: SightSpacing.space2) {
            ActivityActorMark(actor: detail.sentence.actor)
                .frameProbe("strip.mark")
            sentence(detail.sentence)
                .padding(.leading, SightSpacing.space1)
                .frame(maxWidth: .infinity, minHeight: ActivityLayout.tile, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// `content` in a scroll view that takes the room it is offered and, for `ViewThatFits`, needs `least` of it, as a
    /// scroll view's ideal height is none, so that it is the variant that fits where the whole content does not.
    /// Where nothing scrolls (a preview, a frame check: `activityTimelineScrolls`) the content is drawn from the top
    /// and cut at the frame's bottom, as a scroll view drawn at its first position would show it.
    @ViewBuilder
    private func scrolling(_ content: some View, leaving least: CGFloat) -> some View {
        if scrolls {
            ScrollView(.vertical) {
                content
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minHeight: least, idealHeight: least, maxHeight: .infinity)
            .frameProbe("strip.scroll")
        } else {
            // Laid out at its own height, as a scroll view lays its content out, and then cut: offered the frame's
            // height instead, a stack would draw its parts over one another.
            content
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: least, idealHeight: least, maxHeight: .infinity, alignment: .top)
                .clipped()
                .frameProbe("strip.scroll")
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
        if field.kind == .verdict, let explanation = ActivitySelection.offer(of: row) {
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
