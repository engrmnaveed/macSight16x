// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// A card of the System overview (B16: `.card`): `surface-1` with a 1 pt outline in `line` and `radius-lg` corners.
/// With Increase Contrast the outline is `line-strong` (tokens.json, `increaseContrast.rules`). The frame's shadow
/// (`shadow-1`, light theme only) is not a generated token and is not drawn: the outline carries the edge.
struct SystemCardShape: ViewModifier {
    var fill: Color = SightColor.surface1

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous)
        let stronger = contrastOverride ?? (contrast == .increased)
        // The fill is drawn as a shape in a closure, not `background(_:in:)`, which would also give every background
        // inside the card, such as the table's bands, the card's rounded corners.
        content
            .background { shape.fill(fill) }
            .overlay {
                shape.strokeBorder(stronger ? SightColor.lineStrong : SightColor.line, lineWidth: HairlineDivider.width)
            }
    }
}

extension View {
    /// Draws a System card behind and around the view.
    func systemCard(fill: Color = SightColor.surface1) -> some View {
        modifier(SystemCardShape(fill: fill))
    }
}

/// A skeleton: a block in `surface-3` where a value, a chart or a row will be, at its final size (F7, loading). Never
/// a spinner. Hidden from VoiceOver: the view around it says "not read yet".
struct SystemSkeleton: View {
    var width: CGFloat?
    var height: CGFloat = SystemLayout.skeletonLine

    var body: some View {
        RoundedRectangle(cornerRadius: SystemLayout.skeletonRadius, style: .continuous)
            .fill(SightColor.surface3)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .accessibilityHidden(true)
    }
}

/// A skeleton as wide as a share of the room it has.
struct SystemSkeletonShare: View {
    let share: CGFloat

    var body: some View {
        GeometryReader { proxy in
            SystemSkeleton(width: proxy.size.width * share)
        }
        .frame(height: SystemLayout.skeletonLine)
        .accessibilityHidden(true)
    }
}

/// A panel's header: its label, its value and, after them, its second line (B16: `.pnh`, 26 pt, 8 apart).
///
/// The second line shares the first when there is room; where there is none it takes a line of its own under the
/// label and value, so a number or a word is never cut (`SystemFitTests`).
struct SystemPanelHeader<Value: View, Detail: View>: View {
    let label: String
    var alignment: VerticalAlignment = .firstTextBaseline
    var hasDetail = true
    /// What the frame checks call the header.
    var probe = "panel.header"
    @ViewBuilder let value: Value
    @ViewBuilder let detail: Detail

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: alignment, spacing: SystemLayout.headerGap) {
                labelText
                value.frameProbe(probe + ".value")
                detail.frameProbe(probe + ".detail")
            }
            .frame(height: SystemLayout.headerHeight)
            .frameProbe(probe)
            if hasDetail {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: alignment, spacing: SystemLayout.headerGap) {
                        labelText
                        value.frameProbe(probe + ".value")
                    }
                    .frame(height: SystemLayout.headerHeight)
                    detail.frameProbe(probe + ".detail")
                }
                .frameProbe(probe)
            }
        }
    }

    /// `.lbl` in the frame is 11/14 semibold, which no type token is; `caption` is the nearest (as the dropdowns').
    private var labelText: some View {
        Text(verbatim: label)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
            .fixedSize()
            .frameProbe(probe + ".label")
    }
}

/// A header's value in `stat` (or the style given: the CPU detail's `stat-xl`), or what stands in its place: "—" in
/// `ink-3`, a quiet word in `caption`, a block before anything has been read (copy guide §5). A quantity is written
/// whole ("412 GB").
struct SystemStatValue: View {
    let readout: VitalReadout
    var style: TypeStyle = .stat

    var body: some View {
        Group {
            switch readout.shown {
            case let .text(text):
                Text(verbatim: text).sightType(style).foregroundStyle(SightColor.ink)
            case let .quantity(quantity):
                Text(verbatim: quantity.text).sightType(style).foregroundStyle(SightColor.ink)
            case .invalid:
                Text(verbatim: SightFormatter.placeholder).sightType(style).foregroundStyle(SightColor.ink3)
            case let .word(word):
                Text(verbatim: word).sightType(.caption).foregroundStyle(SightColor.ink3)
            case .placeholderBlock:
                PlaceholderBlock()
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// One rate of the network panel's header: an arrow and the number in `stat` (received) or `body-strong` (sent), then
/// its unit in `caption`, `ink-3` (B16: "↓ 4.2 MB/s", "↑ 310 KB/s"). A state without a value keeps the arrow and puts
/// its word after it. The arrow is drawn and never read.
struct SystemRateValue: View {
    let direction: VitalRateLine.Direction
    let readout: VitalReadout
    let style: TypeStyle

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space1) {
            switch readout.shown {
            case let .quantity(quantity):
                number(direction.arrow + " " + quantity.number, SightColor.ink)
                unit(quantity.unit)
            case let .text(text):
                number(direction.arrow + " " + text, SightColor.ink)
            case .invalid:
                number(direction.arrow + " " + SightFormatter.placeholder, SightColor.ink3)
            case let .word(word):
                number(direction.arrow, SightColor.ink)
                unit(word)
            case .placeholderBlock:
                number(direction.arrow, SightColor.ink)
                PlaceholderBlock()
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func number(_ text: String, _ color: Color) -> some View {
        Text(verbatim: text).sightType(style).foregroundStyle(color)
    }

    private func unit(_ text: String) -> some View {
        Text(verbatim: text).sightType(.caption).foregroundStyle(SightColor.ink3)
    }
}

/// The note that stands where an unavailable panel's chart would be: a dashed outline in `line-strong` with a dash
/// and the cause (F7, unavailable). It is as tall as the chart, so the panel keeps its size.
struct SystemUnavailableNote: View {
    let text: String
    /// How tall it is at the least: a panel's chart (56), or the place of what it stands in for.
    var height = SystemLayout.chartHeight

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space2) {
            Image(systemName: "minus")
                .font(TypeStyle.caption.font)
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(SightSpacing.space2)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        .overlay(
            shape.strokeBorder(
                SightColor.lineStrong,
                style: StrokeStyle(lineWidth: HairlineDivider.width, dash: SystemLayout.noteDash)
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// One row of a panel's list of the apps that use the most (B16: `.tu`): a glyph, the name, and the figure, 28 pt
/// tall with a line on top inside it. A caption between them says what the figure is where the panel does.
struct SystemPanelRow: View {
    let row: SystemPanelModel.Row
    let caption: String?
    /// What the frame checks call the row: "panel.cpu.row.0".
    var probe = "row"

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            ProcessGlyph(isApp: row.isApp)
            Text(verbatim: row.name)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe(probe + ".name")
            if let caption {
                Text(verbatim: caption)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .fixedSize()
                    .frameProbe(probe + ".caption")
            }
            ReadoutText(readout: row.figure, style: .data)
                .frameProbe(probe + ".figure")
        }
        .frame(minHeight: SystemLayout.rowHeight)
        .topHairline()
        .frameProbe(probe)
        .accessibilityElement(children: .ignore)
        .spoken(row.spoken)
    }
}
