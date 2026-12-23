// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// A Sent or Received cell at the trailing edge of its column: a size in `data` and `ink` with tabular figures (B4:
/// `.num`); "At least 1.2 MB" in `caption` and `ink`, and what is not known in `caption` and `ink-3`, since those are
/// words, which take the text style. "0 of 1.2 MB" is a size too; under 1 KB ("0 of 999 bytes") it is wider than the
/// column in `data`, and takes `caption` rather than lose its end.
struct ActivityAmountCell: View {
    let amount: ActivityAmount

    var body: some View {
        ViewThatFits(in: .horizontal) {
            words(Self.type(amount.kind))
            words(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func words(_ type: TypeStyle) -> some View {
        Text(verbatim: amount.text)
            .sightType(type)
            .monospacedDigit()
            .foregroundStyle(Self.ink(amount.kind))
            .lineLimit(1)
    }

    /// The type of an amount's words: `data` for a size and for the dash of an event that has none (B4: `.num`),
    /// `caption` for the words.
    static func type(_ kind: ActivityAmount.Kind) -> TypeStyle {
        switch kind {
        case .exact, .noValue: .data
        case .atLeast, .notKnownYet, .notKnown: .caption
        }
    }

    /// The color of an amount's words: `ink` for an amount, `ink-3` for one not known and for the dash of an event
    /// that has none.
    static func ink(_ kind: ActivityAmount.Kind) -> Color {
        switch kind {
        case .exact, .atLeast: SightColor.ink
        case .notKnownYet, .notKnown, .noValue: SightColor.ink3
        }
    }
}

/// The verdict (B4: `.chip`): a chip `ActivityLayout.chipHeight` high with `radius-sm` corners and `space-2` at each
/// side, its glyph and word in `caption`, in the verdict's tone (`ActivityVerdictTone`); with Increase Contrast it
/// gains a `line` outline (`.sight.ic .chip`). "Not a connection" is no chip: its word alone in `caption` and
/// `ink-3`. The glyph is hidden from VoiceOver: the word says the verdict, so it is never told by color or shape
/// alone.
struct ActivityVerdictChip: View {
    let verdict: ActivityTableRow.Verdict
    let text: String

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        if verdict == .notAConnection {
            Text(verbatim: text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
        } else {
            let tone = ActivityVerdictTone(verdict)
            let shape = RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
            HStack(spacing: SightSpacing.space1) {
                if let symbol = tone.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: ActivityLayout.chipGlyph, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(verbatim: text)
                    .sightType(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(tone.ink)
            .padding(.horizontal, SightSpacing.space2)
            .frame(height: ActivityLayout.chipHeight)
            .background(tone.fill, in: shape)
            .overlay {
                if contrastOverride ?? (contrast == .increased) {
                    shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
                }
            }
        }
    }
}

/// A verdict chip's colors and glyph (B4: `.chip`, `.chip.notice`, `.chip.danger`; design system §4): the passes and
/// "Seen only" neutral, `surface-2` and `ink-2`, a check for a pass and no glyph for "Seen only"; a note in `notice`, a
/// hold in `warn` and a stop in `danger`, each on its soft color, with the glyphs the timeline's leads use.
struct ActivityVerdictTone: Equatable {
    let fill: Color
    let ink: Color
    let symbol: String?

    init(_ verdict: ActivityTableRow.Verdict) {
        switch verdict {
        case .inScope, .allowed:
            (fill, ink, symbol) = (SightColor.surface2, SightColor.ink2, "checkmark")
        case .notDecided, .notAConnection:
            (fill, ink, symbol) = (SightColor.surface2, SightColor.ink2, nil)
        case .new, .noted:
            (fill, ink, symbol) = (SightColor.noticeSoft, SightColor.notice, ActivityLead.symbol(.new))
        case .held, .heldAnswerNotKnown:
            (fill, ink, symbol) = (SightColor.warnSoft, SightColor.warn, ActivityLead.symbol(.held))
        case .stopped, .stoppedByYou:
            (fill, ink, symbol) = (SightColor.dangerSoft, SightColor.danger, ActivityLead.symbol(.stopped))
        }
    }
}

/// A gap's row across the table (views.md §13.8, §13.10): the time it ended in the Time column, with its day beneath on
/// another day as a row has, then the neutral mark with an ellipsis and its sentence in `body` and `ink-2` across the
/// other columns, at least `size-row` high. One element for VoiceOver: the sentence, then the time and its day.
struct ActivityTableGapRow: View {
    let gap: ActivityGapLine
    let now: Date
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        HStack(spacing: SightSpacing.space3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: formatter.clockTime(gap.time))
                    .sightType(.dataSmall)
                    .foregroundStyle(SightColor.ink2)
                if let day = gap.shownDay(now: now, formatter: formatter) {
                    Text(verbatim: day)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .frameProbe("row.\(place).day")
                }
            }
            .lineLimit(1)
            .frame(width: ActivityLayout.timeColumn, alignment: .leading)
            .frameProbe("row.\(place).time")
            HStack(spacing: ActivityLayout.actorGap) {
                ActivityActorMark(actor: .other, symbol: ActivityActorMark.Symbol.gap)
                Text(verbatim: gap.text)
                    .sightType(ActivityStyle.sentence)
                    .foregroundStyle(SightColor.ink2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).sentence")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
        .frameProbe("row.\(place)")
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.tableGap(gap, now: now, formatter: formatter))
    }
}

extension ActivityGapLine {
    /// The day the gap ended, beneath its time in the 4× table, when it is not the day of `now` ("Yesterday", "Nov
    /// 29"), as a row shows its day; `nil` on the day of `now`.
    func shownDay(now: Date, formatter: SightFormatter) -> String? {
        formatter.calendar.isDate(time, inSameDayAs: now) ? nil : formatter.day(time, now: now)
    }
}
