// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// A value in a dropdown's rows, in a type style, or what stands in its place: "—" in `ink-3`, a quiet word in
/// `caption`, or a block before anything has been read (copy guide §5).
struct ReadoutText: View {
    let readout: VitalReadout
    var style: TypeStyle = .dataSmall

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

extension VitalReadout {
    /// Whether it shows a value, as opposed to a state in a value's place.
    var hasValue: Bool {
        switch shown {
        case .text, .quantity: true
        case .word, .invalid, .placeholderBlock: false
        }
    }

    /// The readout without its trend: what is drawn, what is read and the help tag, which is all a dropdown shows. Two
    /// readouts that draw and read the same are then equal, whatever the trend.
    var withoutTrend: VitalReadout {
        VitalReadout(shown: shown, spoken: spoken, help: help)
    }

    /// What a dropdown shows and reads for a metric at a moment: what `init(metric:window:scale:formatter:)` gives
    /// there, without the trend, which no dropdown draws or reads (`withoutTrend`).
    ///
    /// What a metric shows at a moment depends only on its point current then, its gaps and its interval
    /// (`VitalMetric.state(at:)`), so the readout is made from those alone: a chart's line of the hour is not gone
    /// through every second for a trend nobody reads.
    static func dropdownValue(_ metric: VitalMetric, at now: Date, formatter: SightFormatter) -> VitalReadout {
        let series = metric.series
        let current = VitalMetric(
            unit: metric.unit,
            availability: metric.availability,
            series: VitalSeries(
                readInterval: series.readInterval,
                points: series.current(at: now).map { [$0] } ?? [],
                gaps: series.gaps
            )
        )
        return VitalReadout(
            metric: current,
            window: DateInterval(start: now, duration: 0),
            scale: .fraction,
            formatter: formatter
        ).withoutTrend
    }
}

/// How one part of a bar is filled. Parts differ by pattern as well as color (screen-spec A7).
enum BarFill: Hashable {
    /// `ink-3`: a figure's own bar, and the per-core bars.
    case neutral
    /// `viz-1`, solid: the first part.
    case first
    /// `viz-2`, in diagonal stripes: the second part.
    case second
    /// `viz-3`, in stripes across: the third part.
    case third
}

/// A horizontal bar on `surface-3` with parts laid left to right, each a share of the whole width (A7: `.hbar`).
/// Shares are clamped so the parts never run past the bar; a part with no share draws nothing.
///
/// In a row under the pointer the tint is `surface-3` as well, so the bar is on `surface-1` there: what it is a share
/// of shows as it does at rest.
struct ShareBar: View {
    struct Part: Hashable {
        let share: Double
        let fill: BarFill
    }

    let parts: [Part]
    var height = DropdownLayout.barHeight

    @Environment(\.isOnTint) private var isOnTint

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(Array(Self.widths(parts, total: proxy.size.width).enumerated()), id: \.offset) { index, width in
                    // A pattern's shape runs past its part's edges, so each part is cut to its own rectangle.
                    BarPartFill(fill: parts[index].fill).frame(width: width).clipped()
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(isOnTint ? SightColor.surface1 : SightColor.surface3)
        .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusXs, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Each part's width: its share of the total, after the parts before it, never past the end.
    static func widths(_ parts: [Part], total: CGFloat) -> [CGFloat] {
        var used = 0.0
        return parts.map { part in
            let share = part.share.isFinite ? min(max(part.share, 0), 1 - used) : 0
            used += share
            return CGFloat(share) * total
        }
    }
}

/// The fill of one part of a bar.
private struct BarPartFill: View {
    let fill: BarFill

    var body: some View {
        switch fill {
        case .neutral: Rectangle().fill(SightColor.ink3)
        case .first: Rectangle().fill(SightColor.viz1)
        case .second: DiagonalStripes().fill(SightColor.viz2)
        case .third: CrossStripes().fill(SightColor.viz3)
        }
    }
}

/// Diagonal stripes rising to the right, as wide and as far apart as a chart's dashes (`stroke-dash-on`,
/// `stroke-dash-off`; A7b: `.hbar > b.v2`). The stripes cover the whole rectangle and run past it; `ShareBar` clips
/// each part to its own.
private struct DiagonalStripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let period = SightStroke.strokeDashOn + SightStroke.strokeDashOff
        var left = rect.minX - rect.height
        while left < rect.maxX {
            path.addLines([
                CGPoint(x: left, y: rect.maxY),
                CGPoint(x: left + SightStroke.strokeDashOn, y: rect.maxY),
                CGPoint(x: left + SightStroke.strokeDashOn + rect.height, y: rect.minY),
                CGPoint(x: left + rect.height, y: rect.minY),
            ])
            path.closeSubpath()
            left += period
        }
        return path
    }
}

/// Upright stripes (A7b: `.hbar > b.v3`).
private struct CrossStripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let stripes = DropdownLayout.barStripes
        var left = rect.minX
        while left < rect.maxX {
            path.addRect(CGRect(x: left, y: rect.minY, width: min(stripes.on, rect.maxX - left), height: rect.height))
            left += stripes.on + stripes.off
        }
        return path
    }
}

/// How a chart series is drawn: its color and its dash, so two series differ by more than color (screen-spec A7).
enum ChartLine: Hashable, CaseIterable {
    /// `ink-3`, solid: a whole-Mac line, neutral, as the battery's charge (screen-spec A7; the frames' `.sn`).
    case neutral
    /// `viz-1`, solid.
    case solid
    /// `viz-2`, dashed with the stroke tokens.
    case dashed
    /// `viz-3`, dotted.
    case dotted

    var color: Color {
        switch self {
        case .neutral: SightColor.ink3
        case .solid: SightColor.viz1
        case .dashed: SightColor.viz2
        case .dotted: SightColor.viz3
        }
    }

    var dash: [CGFloat] {
        switch self {
        case .neutral, .solid: []
        case .dashed: Sparkline.Stroke.dash
        case .dotted: DropdownLayout.dots
        }
    }

    /// A dotted line has round caps so its short dashes read as dots.
    var cap: CGLineCap {
        self == .dotted ? .round : .butt
    }

    /// The part of a bar drawn in the same color and pattern.
    var barFill: BarFill {
        switch self {
        case .neutral: .neutral
        case .solid: .first
        case .dashed: .second
        case .dotted: .third
        }
    }
}

/// A legend key: a short line in a series' color and dash, then its label in `caption`, `ink-2` (A7: `.key`).
struct ChartKey: View {
    let label: String
    let line: ChartLine

    var body: some View {
        HStack(spacing: SightSpacing.space1) {
            KeyLine(line: line)
                .frame(width: DropdownLayout.keyLine.width, height: DropdownLayout.keyLine.height)
            Text(verbatim: label)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// The key's line, drawn across the middle of its frame.
private struct KeyLine: View {
    let line: ChartLine

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: CGPoint(x: 0, y: proxy.size.height / 2))
                path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 2))
            }
            .stroke(
                line.color,
                style: StrokeStyle(lineWidth: DropdownLayout.keyLine.height, lineCap: line.cap, dash: line.dash)
            )
        }
    }
}

/// The 20 pt tile in a top-users row: a neutral glyph for an app or for a process outside any app. No app's own icon
/// is loaded, since that would open a file at a path read from the system (CLAUDE.md, hard rule 4).
struct ProcessGlyph: View {
    let isApp: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
        Image(systemName: isApp ? "macwindow" : "terminal")
            .font(TypeStyle.micro.font)
            .foregroundStyle(SightColor.ink2)
            .frame(width: DropdownLayout.iconSize, height: DropdownLayout.iconSize)
            .background(SightColor.surface3, in: shape)
            .overlay(shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width))
            .accessibilityHidden(true)
    }
}

extension View {
    /// A 1 pt line along the top edge, inside the view: the frames' `border-top` on a row whose height includes it.
    func topHairline() -> some View {
        overlay(alignment: .top) { HairlineDivider() }
    }
}
