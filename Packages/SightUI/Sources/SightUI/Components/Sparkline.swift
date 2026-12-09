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

    /// The stroke of a sparkline, from the stroke tokens.
    enum Stroke {
        /// The second series' dash: on, then off.
        static let dash = [SightStroke.strokeDashOn, SightStroke.strokeDashOff]

        /// The width for a contrast setting.
        static func width(increasedContrast: Bool) -> CGFloat {
            increasedContrast ? SightStroke.strokeSparklineContrast : SightStroke.strokeSparkline
        }
    }

    private let metrics: [(VitalMetric, LineStyle)]
    private let window: DateInterval
    private let scale: SparklineScale
    private let color: Color

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    /// Makes a sparkline of the lines of one or more metrics that share a window and a scale. The first is solid,
    /// the rest dashed.
    public init(_ metrics: [VitalMetric], window: DateInterval, scale: SparklineScale, color: Color = SightColor.ink3) {
        self.metrics = metrics.enumerated().map { ($1, $0 == 0 ? .solid : .dashed) }
        self.window = window
        self.scale = scale
        self.color = color
    }

    public var body: some View {
        let width = Stroke.width(increasedContrast: increasedContrast(contrastOverride, system: contrast))
        ZStack {
            ForEach(metrics.indices, id: \.self) { index in
                let (metric, style) = metrics[index]
                SparklineShape(metric: metric, window: window, scale: scale)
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

/// One metric's lines as a shape, laid out in the shape's rectangle. A stroke may reach past the rectangle by half
/// its width, as the frame's does.
struct SparklineShape: Shape {
    let metric: VitalMetric
    let window: DateInterval
    let scale: SparklineScale

    func path(in rect: CGRect) -> Path {
        let geometry = SparklineGeometry(metric: metric, window: window, scale: scale, size: rect.size)
        return Sparkline.path(geometry).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
