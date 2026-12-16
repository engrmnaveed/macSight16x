// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// One line of the timeline (B3: `.ln`): the actor's mark, the sentence and the time, at least `size-row` high, with
/// `space-4` before and after and `space-3` between the parts. The sentence is `ActivityStyle.sentence`, `body`, in
/// `ink` on one line, cut at its end where the row is too narrow (`.trunc`), each name in `ActivityStyle.name`; a lead
/// word ("Stopped:") is in its notice's color at weight 600, after its glyph in the same color (`ActivityLead`). The
/// time is `caption` in `ink-3`, set to the trailing edge of its column (`ActivityLayout.timeWidth`).
///
/// One element for VoiceOver: the plain reading, then the time (`ActivitySpoken.line`); the glyph is not read, since
/// the lead word is in the reading. Nothing animates.
struct ActivityRow: View {
    let line: ActivityLine
    let now: Date
    /// The row's place in the list, for the frame checks' names.
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        ActivityRowLayout(place: place, time: line.shownTime(now: now, formatter: formatter)) {
            ActivityActorMark(actor: line.actor)
        } sentence: {
            HStack(spacing: SightSpacing.space1) {
                if line.hasLead, let notice = line.notice {
                    Image(systemName: ActivityLead.symbol(notice))
                        .font(ActivityLead.style.font)
                        .foregroundStyle(ActivityLead.color(notice))
                        .accessibilityHidden(true)
                        .frameProbe("row.\(place).lead")
                }
                Text(line.text)
                    .sightType(ActivityStyle.sentence)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).sentence")
            }
        }
        .spoken(ActivitySpoken.line(line, now: now, formatter: formatter))
    }
}

/// The line for a gap in what Sight could see (views.md §13.8): a neutral mark with an ellipsis, the sentence in
/// `body` and `ink-2`, so that it reads as a note about Sight beside what the actors did, and the time the gap ended.
/// One element for VoiceOver: the sentence, then the time.
struct ActivityGapRow: View {
    let gap: ActivityGapLine
    let now: Date
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let time = formatter.timestamp(gap.time, now: now)
        ActivityRowLayout(place: place, time: time) {
            ActivityActorMark(actor: .other, symbol: ActivityActorMark.Symbol.gap)
        } sentence: {
            Text(verbatim: gap.text)
                .sightType(ActivityStyle.sentence)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("row.\(place).sentence")
        }
        .spoken(ActivitySpoken.gap(gap, now: now, formatter: formatter))
    }
}

/// A row's three parts in B3's places: the mark, the sentence in the room left, and the time at the trailing edge of
/// its column. One element for VoiceOver, which the row names.
private struct ActivityRowLayout<Mark: View, Sentence: View>: View {
    let place: Int
    let time: String
    @ViewBuilder let mark: () -> Mark
    @ViewBuilder let sentence: () -> Sentence

    var body: some View {
        HStack(spacing: SightSpacing.space3) {
            mark()
                .frameProbe("row.\(place).mark")
            sentence()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("row.\(place).sentenceColumn")
            Text(verbatim: time)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .frameProbe("row.\(place).time")
                .frame(width: ActivityLayout.timeWidth, alignment: .trailing)
                .frameProbe("row.\(place).timeColumn")
        }
        .padding(.horizontal, SightSpacing.space4)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
        .frameProbe("row.\(place)")
        .accessibilityElement(children: .ignore)
    }
}
