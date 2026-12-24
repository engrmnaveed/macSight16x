// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The mark beside the product's name (D1).
struct FirstRunMark: View {
    var body: some View {
        HStack(spacing: FirstRunLayout.markSpacing) {
            MeterView(FirstRunLayout.mark, multiple: FirstRunLayout.markMultiple)
                .frameProbe("mark")
            SightWordmark()
                .frameProbe("name")
        }
    }
}

/// A screen's title in `display` and its sentences in `body`, `ink-2` (D1, D2, D6).
///
/// The title is a heading whose value is the step, so whoever listens hears both as a screen comes. It asks for
/// VoiceOver's focus when it appears, and each screen's is another view.
struct FirstRunHead: View {
    let page: FirstRunPage
    /// The most the title runs across, where a frame says.
    var titleWidth: CGFloat?

    @AccessibilityFocusState private var titleIsRead: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: FirstRunLayout.sentenceSpacing) {
            Text(verbatim: page.title)
                .sightType(.display)
                .foregroundStyle(SightColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("title")
                .frame(maxWidth: titleWidth, alignment: .leading)
                .spoken(SpokenElement(label: page.title, value: page.step.spoken))
                .accessibilityAddTraits(.isHeader)
                .readingFocus($titleIsRead)
            ForEach(page.paragraphs.indices, id: \.self) { index in
                Text(verbatim: page.paragraphs[index])
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("paragraph.\(index)")
                    .frame(maxWidth: FirstRunLayout.sentenceWidth, alignment: .leading)
            }
        }
        .onAppear { titleIsRead = true }
    }
}

/// Glance's vitals as they are now, in a card (D2). They are no buttons here: the way to them is the menu bar.
/// Before the first reading the card is empty, at its size.
struct FirstRunVitals: View {
    let vitals: GlanceVitalsModel?

    var body: some View {
        Group {
            if let vitals {
                GlanceVitalsStrip(tiles: vitals.tiles, window: vitals.window)
            } else {
                Color.clear
            }
        }
        .frame(width: GlanceLayout.contentWidth, height: GlanceLayout.stripHeight)
        .systemCard()
        .frameProbe("vitals")
    }
}

/// What Sight doesn't show: a heading, and a line for each thing, an unlit cell of the meter before it (M6-15).
struct FirstRunList: View {
    let list: FirstRunPage.List

    var body: some View {
        VStack(alignment: .leading, spacing: SightSpacing.space2) {
            Text(verbatim: list.heading)
                .sightType(.bodyStrong)
                .foregroundStyle(SightColor.ink)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("list.heading")
            ForEach(list.lines.indices, id: \.self) { index in
                HStack(spacing: SightSpacing.space2) {
                    cell
                        .frameProbe("list.\(index).cell")
                    Text(verbatim: list.lines[index])
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe("list.\(index)")
                }
            }
        }
    }

    private var cell: some View {
        let side = MeterPicture.BarGlyph.cell * FirstRunLayout.listCellMultiple
        return Rectangle()
            .fill(SightColor.cellOff)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

/// The meter as it is now, enlarged, with its rows named (D6). It reads as one element: the names, from the top.
struct FirstRunMeter: View {
    let meter: MeterPicture?
    let rows: FirstRunPage.MeterRows

    private static let side = SightSize.sizeBarGlyph * FirstRunLayout.markMultiple

    var body: some View {
        HStack(spacing: FirstRunLayout.meterSpacing) {
            Group {
                if let meter {
                    MeterView(meter, multiple: FirstRunLayout.markMultiple)
                } else {
                    Color.clear
                }
            }
            .frame(width: Self.side, height: Self.side)
            .frameProbe("meter")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.names.indices, id: \.self) { index in
                    Text(verbatim: rows.names[index])
                        .sightType(.caption, lineHeight: FirstRunLayout.meterRowHeight)
                        .foregroundStyle(SightColor.ink2)
                        .frameProbe("meter.row.\(index)")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(rows.label)
        .accessibilityValue(VitalsText.listing(rows.names))
    }
}

/// A dot for each screen, the one shown in `ink` (`.steps`). Hidden from VoiceOver, which has the step with the title.
struct FirstRunSteps: View {
    let step: FirstRunPage.Step

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        HStack(spacing: FirstRunLayout.stepDot) {
            ForEach(1 ... max(step.count, 1), id: \.self) { number in
                Circle()
                    .fill(number == step.number ? SightColor.ink : other)
                    .frame(width: FirstRunLayout.stepDot, height: FirstRunLayout.stepDot)
                    .frameProbe("step.\(number)")
            }
        }
        .accessibilityHidden(true)
    }

    /// `surface-3` is close to the footer's own color, so Increase Contrast takes `line-strong`.
    private var other: Color {
        increasedContrast(contrastOverride, system: contrast) ? SightColor.lineStrong : SightColor.surface3
    }
}
