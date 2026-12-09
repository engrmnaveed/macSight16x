// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// A small line of a metric's recent readings, neutral and without axes (A3).
///
/// It breaks wherever the series has a gap or an unknown reading and draws nothing where there is no data. A
/// second series is dashed, so the two differ by more than color. Decorative to VoiceOver: the view around it says
/// the value and trend in words.
public struct Sparkline: View {
    /// How a series' line is drawn.
    public enum LineStyle: Sendable, Hashable {
        /// A solid line: the first series, or the only one.
        case solid
        /// A dashed line: the second series (sent data).
        case dashed
    }

    /// The stroke widths and dash of a sparkline (`tokens.json` `increaseContrast.rules`, `sight.css` `.spk`).
    enum Stroke {
        /// The stroke width.
        static let width: CGFloat = 1.25
        /// The stroke width with Increase Contrast on.
        static let increasedContrastWidth: CGFloat = 1.75
        /// The second series' dash: on, then off.
        static let dash: [CGFloat] = [3, 2]

        /// The width for a contrast setting.
        static func width(increasedContrast: Bool) -> CGFloat {
            increasedContrast ? increasedContrastWidth : width
        }
    }

    private let series: [(VitalSeries, LineStyle)]
    private let window: DateInterval
    private let scale: SparklineScale
    private let color: Color

    @Environment(\.colorSchemeContrast) private var contrast

    /// Makes a sparkline of one or more series that share a window and a scale. The first is solid, the rest
    /// dashed.
    public init(_ series: [VitalSeries], window: DateInterval, scale: SparklineScale, color: Color = SightColor.ink3) {
        self.series = series.enumerated().map { ($1, $0 == 0 ? .solid : .dashed) }
        self.window = window
        self.scale = scale
        self.color = color
    }

    public var body: some View {
        let width = Stroke.width(increasedContrast: contrast == .increased)
        ZStack {
            ForEach(series.indices, id: \.self) { index in
                let (series, style) = series[index]
                SparklineShape(series: series, window: window, scale: scale)
                    .stroke(
                        color,
                        style: StrokeStyle(
                            lineWidth: width,
                            lineCap: .round,
                            lineJoin: .round,
                            dash: style == .dashed ? Stroke.dash : []
                        )
                    )
            }
        }
        .accessibilityHidden(true)
    }

    /// The geometry's lines as one path. A line of one point is a zero-length segment, which a round cap draws
    /// as a dot.
    nonisolated static func path(_ geometry: SparklineGeometry) -> Path {
        var path = Path()
        for line in geometry.lines {
            guard let first = line.first else { continue }
            path.move(to: first)
            if line.count == 1 {
                path.addLine(to: first)
            } else {
                path.addLines(line)
            }
        }
        return path
    }
}

/// One series' lines as a shape, laid out in the shape's rectangle. A stroke may reach past the rectangle by half
/// its width, as the frame's does.
struct SparklineShape: Shape {
    let series: VitalSeries
    let window: DateInterval
    let scale: SparklineScale

    func path(in rect: CGRect) -> Path {
        let geometry = SparklineGeometry(series: series, window: window, scale: scale, size: rect.size)
        return Sparkline.path(geometry).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
