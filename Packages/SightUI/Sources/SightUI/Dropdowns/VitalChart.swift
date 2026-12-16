// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// One line of a dropdown's chart: what it is called and the metric it draws.
struct ChartSeries {
    let label: String
    let metric: VitalMetric
    let line: ChartLine
}

/// A dropdown's history chart (A7): its title, up to three series over the span on one scale, the scale's top and
/// zero on the right, and the span's start, the legend and "now" below.
///
/// The lines follow the sparklines' rules (`VitalSeries.lines(in:as:)`, docs/engineering/views.md §2): they break at
/// gaps and unknown readings and draw nothing where nothing was read. A share is drawn from 0 to 100 percent; other
/// units from zero to a round top with room above the peak (`SparklineScale.chart(by:in:)`), with the unit in the
/// title. VoiceOver reads the chart as one element: each series' value now and its highest point.
struct VitalChart: View {
    let name: String
    let series: [ChartSeries]
    let window: DateInterval
    let span: DropdownSpan

    @Environment(\.sightFormatter) private var formatter
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let scale = SparklineScale.chart(by: series.map(\.metric), in: window)
        let axis = axisLabel(top: scale.top)
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: axis.unit.map { span.title + " · " + $0 } ?? span.title)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .frameProbe("chart.title")
            HStack(alignment: .top, spacing: DropdownLayout.axisGap) {
                plot(scale: scale)
                    .frame(height: DropdownLayout.chartHeight)
                    .frameProbe("chart.plot")
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: axis.top)
                    Spacer(minLength: 0)
                    Text(verbatim: formatter.count(0))
                }
                .sightType(.micro)
                .foregroundStyle(SightColor.ink3)
                .frame(width: DropdownLayout.axisWidth, height: DropdownLayout.chartHeight, alignment: .trailing)
            }
            .padding(.top, DropdownLayout.titleGap)
            // The span's start, the legend centered in the room between, and "now", 12 apart, as are the keys (A7a;
            // A7b's 10 between keys is off the scale).
            HStack(spacing: SightSpacing.space3) {
                Text(verbatim: formatter.clockTime(window.start))
                    .sightType(.micro)
                    .foregroundStyle(SightColor.ink3)
                    .fixedSize()
                    .frameProbe("chart.start")
                HStack(spacing: SightSpacing.space3) {
                    ForEach(series.indices, id: \.self) { index in
                        ChartKey(label: series[index].label, line: series[index].line)
                            .frameProbe("chart.key.\(index)")
                    }
                }
                .frameProbe("chart.legend")
                .frame(maxWidth: .infinity)
                .frameProbe("chart.legendRoom")
                Text(verbatim: DropdownText.now)
                    .sightType(.micro)
                    .foregroundStyle(SightColor.ink3)
                    .fixedSize()
                    .frameProbe("chart.now")
            }
            .lineLimit(1)
            .padding(.top, SightSpacing.space0_5)
            .padding(.trailing, DropdownLayout.axisWidth + DropdownLayout.axisGap)
            .frameProbe("chart.axis")
        }
        .padding(.vertical, SightSpacing.space2)
        .padding(.horizontal, SightSpacing.space3)
        .background(SightColor.surface1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DropdownText.chart(name, span: span))
        .accessibilityValue(Self.spoken(series, window: window, formatter: formatter))
    }

    /// The grid, then each series' lines on the shared scale.
    private func plot(scale: SparklineScale) -> some View {
        let width = Sparkline.Stroke.width(increasedContrast: increasedContrast(contrastOverride, system: contrast))
        return ZStack(alignment: .topLeading) {
            // The frame's grid: a line across the middle and one along the bottom, each 1 pt.
            Rectangle().fill(SightColor.line)
                .frame(height: HairlineDivider.width)
                .offset(y: DropdownLayout.chartHeight / 2 - HairlineDivider.width / 2)
            Rectangle().fill(SightColor.line)
                .frame(height: HairlineDivider.width)
                .offset(y: DropdownLayout.chartHeight - HairlineDivider.width)
            ForEach(series.indices, id: \.self) { index in
                let line = series[index].line
                VitalChartShape(
                    lines: series[index].metric.lines(in: window),
                    window: window,
                    scale: scale,
                    pixelsPerPoint: displayScale
                )
                .stroke(
                    line.color,
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: line.dash)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// The scale's top as written beside the chart, and the unit the title carries for sizes and rates: "100%";
    /// "10" and "GB".
    private func axisLabel(top: Double) -> (top: String, unit: String?) {
        let unit = series.first?.metric.unit ?? .fraction
        let quantity: SightFormatter.Quantity? = switch unit {
        case .fraction, .load: nil
        case .memoryBytes: Int64(exactly: top.rounded()).flatMap { formatter.memorySizeQuantity($0) }
        case .bytes: Int64(exactly: top.rounded()).flatMap { formatter.byteSizeQuantity($0) }
        case .bytesPerSecond: formatter.byteRateQuantity(bytesPerSecond: top)
        }
        if let quantity {
            return (quantity.number, quantity.unit)
        }
        return (unit == .load ? formatter.loadAverage(top) : formatter.percent(fraction: top), nil)
    }

    /// Each series in words: its value now, and its highest point in the span with when it was. "User, 17%, highest
    /// 44% at 9:14 AM. System, 6%, highest 8% at 9:14 AM."
    static func spoken(_ series: [ChartSeries], window: DateInterval, formatter: SightFormatter) -> String {
        let phrases = series.map { item in
            let now = VitalReadout(metric: item.metric, window: window, scale: .fraction, formatter: formatter)
            let readings = item.metric.lines(in: window).joined()
            guard let peak = readings.max(by: { $0.value < $1.value }),
                  let highest = VitalReadout.written(peak.value, item.metric.unit, formatter, compactRates: false)
            else { return DropdownText.series(item.label, value: now.spoken, highest: nil, at: nil) }
            return DropdownText.series(
                item.label,
                value: now.spoken,
                highest: highest.1,
                at: formatter.clockTime(peak.time)
            )
        }
        return VitalsText.sentences(phrases)
    }
}
