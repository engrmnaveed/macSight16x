// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// How one line of a System chart is drawn: its color and its dash, so two lines differ by more than color.
enum SystemChartStyle: Hashable {
    /// `ink-3`, solid: a whole-Mac line, neutral (B16: `.sn`).
    case neutral
    /// `viz-1`, solid: received data, read data (B16: `.s1`).
    case first
    /// `viz-2`, dashed with the stroke tokens: sent data, written data (B16: `.s2`).
    case second

    var color: Color {
        switch self {
        case .neutral: SightColor.ink3
        case .first: SightColor.viz1
        case .second: SightColor.viz2
        }
    }

    var dash: [CGFloat] {
        self == .second ? Sparkline.Stroke.dash : []
    }

    /// The legend's line style that draws the same color and dash.
    var key: ChartLine {
        self == .second ? .dashed : .solid
    }
}

/// One line of a chart: the metric it draws and how.
struct SystemChartLine: Hashable {
    let metric: VitalMetric
    let style: SystemChartStyle
}

/// One legend key: its words, and what it can say about its line (`ChartKeyState`).
struct SystemChartKey: Hashable {
    let label: String
    let state: ChartKeyState
    let style: SystemChartStyle
}

/// A System panel's history chart (B16): a 1 pt line along the bottom, the lines of one or two metrics over the range
/// on one scale, and legend keys over its top left corner when there are two lines.
///
/// Our own drawing, not Swift Charts (`Scripts/check-imports.swift` bans it here, and thousands of marks redrawn every
/// second would cost too much): each line is a path of the readings `SystemChartGeometry` leaves, which breaks at gaps
/// and unknown readings. Nothing is drawn where nothing was read: no baseline, no zero. VoiceOver reads the chart as
/// one element, whose words the panel gives (`SystemSpoken`). Nothing animates.
struct SystemChart: View {
    let lines: [SystemChartLine]
    let window: DateInterval
    let scale: SparklineScale
    let keys: [SystemChartKey]
    let spoken: SpokenElement
    /// The chart for Audio Graphs.
    let audio: SystemChartDescriptor
    /// What the frame checks call the chart: "panel.network", so its keys are "panel.network.key.0".
    var probe = "chart"
    /// The chart's height: a panel's 56 (B16), or the CPU detail's 96 (B17).
    var height = SystemLayout.chartHeight
    /// Whether a second line crosses the middle, at 50 percent (B17's grid; B16's panels have the bottom line only).
    var showsMiddleLine = false

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let width = Sparkline.Stroke.width(increasedContrast: increasedContrast(contrastOverride, system: contrast))
        ZStack(alignment: .topLeading) {
            // The frame's grid: one line along the bottom (B16: `M0 55.5H276`).
            Rectangle().fill(SightColor.line)
                .frame(height: HairlineDivider.width)
                .frame(maxHeight: .infinity, alignment: .bottom)
            if showsMiddleLine {
                Rectangle().fill(SightColor.line)
                    .frame(height: HairlineDivider.width)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            ForEach(lines.indices, id: \.self) { index in
                let line = lines[index]
                SystemChartShape(
                    metric: line.metric,
                    window: window,
                    scale: scale,
                    pixelsPerPoint: displayScale
                )
                .stroke(
                    line.style.color,
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: line.style.dash)
                )
            }
            if !keys.isEmpty {
                HStack(spacing: SystemLayout.keyGap) {
                    ForEach(keys.indices, id: \.self) { index in
                        SystemKeyView(key: keys[index])
                            .frameProbe("\(probe).key.\(index)")
                    }
                }
                .frameProbe("\(probe).keys")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .spoken(spoken)
        .accessibilityChartDescriptor(audio)
    }
}

/// One line's path, laid out in the shape's rectangle. A stroke may reach past the rectangle by half its width, as
/// the frame's does.
struct SystemChartShape: Shape {
    let metric: VitalMetric
    let window: DateInterval
    let scale: SparklineScale
    let pixelsPerPoint: CGFloat

    func path(in rect: CGRect) -> Path {
        let lines = SystemChartGeometry.lines(
            of: metric,
            in: window,
            scale: scale,
            size: rect.size,
            columns: SystemChartGeometry.columns(width: rect.width, displayScale: pixelsPerPoint)
        )
        var path = Path()
        for line in lines {
            guard let first = line.first else { continue }
            path.move(to: CGPoint(x: first.x + rect.minX, y: first.y + rect.minY))
            if line.count == 1 {
                // A reading between two breaks is a dot: a zero-length segment, which a round cap draws.
                path.addLine(to: CGPoint(x: first.x + rect.minX, y: first.y + rect.minY))
            } else {
                path.addLines(line.map { CGPoint(x: $0.x + rect.minX, y: $0.y + rect.minY) })
            }
        }
        return path
    }
}

/// A legend key: a short line in a series' color and dash, then its label in `caption`, `ink-2`; for a line this Mac
/// cannot read, the key keeps its name, draws no sample, and is followed by "unavailable" in `ink-3`.
struct SystemKeyView: View {
    let key: SystemChartKey

    var body: some View {
        HStack(spacing: SightSpacing.space1) {
            if key.state.drawsLineSample {
                ChartKey(label: key.label, line: key.style.key)
            } else {
                Text(verbatim: key.label)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .lineLimit(1)
                    .fixedSize()
            }
            if let note = key.state.shownNote {
                Text(verbatim: note)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}
