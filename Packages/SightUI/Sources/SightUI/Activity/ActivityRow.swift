// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// One line of the timeline (B3: `.ln`): the actor's mark, the sentence and the time, at least `size-row` high, with
/// `space-4` before and after and `space-3` between the parts. The sentence is `ActivityStyle.sentence`, `body`, in
/// `ink` on one line, cut at its end where the row is too narrow (`.trunc`), each name in `ActivityStyle.name`; the
/// time is `caption` in `ink-3`, set to the trailing edge of its 72 pt column.
///
/// One element for VoiceOver: the plain reading, then the time (`ActivitySpoken.line`). Nothing animates.
struct ActivityRow: View {
    let line: ActivityLine
    let now: Date
    /// The row's place in the list, for the frame checks' names.
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        HStack(spacing: SightSpacing.space3) {
            ActivityActorMark(actor: line.actor)
                .frameProbe("row.\(place).mark")
            Text(line.text)
                .sightType(ActivityStyle.sentence)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("row.\(place).sentence")
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("row.\(place).sentenceColumn")
            Text(verbatim: line.shownTime(now: now, formatter: formatter))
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
        .spoken(ActivitySpoken.line(line, now: now, formatter: formatter))
    }
}
