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
/// title. VoiceOver reads the chart as one element: each series' value at the chart's "now" and its highest point.
///
/// **Drawn again only when a pixel column changes** (§6.10). The window ends at "now" stepped back to a whole step of
/// one pixel column (`ChartStep`), and the chart is worked out from it as a `ChartPicture`: each second the picture is
/// made again, and the chart is drawn again only when it differs, at most once a step, not once a second. Its lines are
/// thinned to the plot's pixel columns when they are stroked (`VitalChartShape`).
struct VitalChart: View {
    let name: String
    let series: [ChartSeries]
    /// The span that ends now. The chart draws it stepped back.
    let window: DateInterval
    let span: DropdownSpan

    @Environment(\.sightFormatter) private var formatter
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ChartDrawing(picture: ChartPicture(
            name: name,
            series: series,
            window: ChartStep.stepped(window, by: ChartStep.step(span: window.duration, displayScale: displayScale)),
            span: span,
            formatter: formatter
        ))
        .equatable()
    }

    /// Each series in words: its value at the window's end, and its highest point in the window with when it was.
    /// "User, 17%, highest 44% at 9:14 AM. System, 6%, highest 8% at 9:14 AM."
    nonisolated static func spoken(_ series: [ChartSeries], window: DateInterval, formatter: SightFormatter) -> String {
        spoken(series, lines: series.map { $0.metric.lines(in: window) }, window: window, formatter: formatter)
    }

    /// The words, from each series' lines in the window already worked out.
    nonisolated static func spoken(
        _ series: [ChartSeries],
        lines: [[[VitalSeries.Reading]]],
        window: DateInterval,
        formatter: SightFormatter
    ) -> String {
        let phrases = zip(series, lines).map { item, lines in
            let now = VitalReadout.dropdownValue(item.metric, at: window.end, formatter: formatter)
            guard let peak = read(lines, of: item.metric, in: window).max(by: { $0.value < $1.value }),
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

    /// The readings of a metric's lines in a window that were read, so what is spoken as a reading is one: without
    /// the value worked out where a line crosses the window's start, between the readings either side of it, and
    /// without the newest value held flat to the window's end (`VitalSeries.lines(in:as:)`). Both are drawn; neither
    /// was read at its time. Only those two times can hold such a value, and each is kept when a reading was taken at
    /// exactly that time.
    nonisolated static func read(
        _ lines: [[VitalSeries.Reading]],
        of metric: VitalMetric,
        in window: DateInterval
    ) -> [VitalSeries.Reading] {
        let points = metric.series.points
        let readAtStart = points.first { $0.time >= window.start }?.time == window.start
        let readAtEnd = points.last { $0.time <= window.end }?.time == window.end
        return lines.joined().filter { reading in
            if reading.time == window.start {
                return readAtStart
            }
            if reading.time == window.end {
                return readAtEnd
            }
            return true
        }
    }
}

/// What a dropdown's chart draws at one moment, worked out once from its series in a window: each series' lines, the
/// scale they share, the words of the title and the axis, and what VoiceOver reads. Two equal pictures draw the same
/// pixels, so the chart is drawn again only when its picture changes.
struct ChartPicture: Hashable {
    /// One series as drawn: its key's words and line, and its lines in the window.
    struct Line: Hashable {
        let label: String
        let style: ChartLine
        let readings: [[VitalSeries.Reading]]
    }

    /// The window drawn: the span, ending at the chart's "now".
    let window: DateInterval
    let scale: SparklineScale
    let lines: [Line]
    /// The title: the span, with the unit for sizes and rates ("Last hour · GB").
    let title: String
    /// The scale's top and its zero, as written beside the plot.
    let top: String
    let zero: String
    /// The window's start, as a clock time.
    let start: String
    /// What VoiceOver reads: the chart's name and span, then each series.
    let label: String
    let value: String

    init(name: String, series: [ChartSeries], window: DateInterval, span: DropdownSpan, formatter: SightFormatter) {
        let lines = series.map { $0.metric.lines(in: window) }
        let unit = series.first?.metric.unit ?? .fraction
        let scale = Self.scale(lines, unit: unit)
        let axis = Self.axis(top: scale.top, unit: unit, formatter: formatter)
        self.window = window
        self.scale = scale
        self.lines = zip(series, lines).map { Line(label: $0.label, style: $0.line, readings: $1) }
        title = axis.unit.map { span.title + " · " + $0 } ?? span.title
        top = axis.top
        zero = formatter.count(0)
        start = formatter.clockTime(window.start)
        label = DropdownText.chart(name, span: span)
        value = VitalChart.spoken(series, lines: lines, window: window, formatter: formatter)
    }

    /// The scale of `SparklineScale.chart(by:in:)`, from the lines already worked out: fixed for a share, a round top
    /// over the highest point otherwise.
    static func scale(_ lines: [[[VitalSeries.Reading]]], unit: VitalUnit) -> SparklineScale {
        guard unit != .fraction else { return .fraction }
        let peak = lines.flatMap { $0.joined() }.map(\.value).max() ?? 0
        return SparklineScale(top: SparklineScale.chartTop(peak: peak, unit: unit))
    }

    /// The scale's top as written beside the chart, and the unit the title carries for sizes and rates: "100%";
    /// "10" and "GB".
    static func axis(top: Double, unit: VitalUnit, formatter: SightFormatter) -> (top: String, unit: String?) {
        let quantity: SightFormatter.Quantity?
        switch unit {
        case .fraction: return (formatter.percent(fraction: top), nil)
        case .load: return (formatter.loadAverage(top), nil)
        case .celsius: return (formatter.temperature(celsius: top), nil)
        case .revolutions: return (formatter.fanSpeed(revolutionsPerMinute: top), nil)
        case .watts: return (formatter.watts(top), nil)
        case .memoryBytes: quantity = Int64(exactly: top.rounded()).flatMap { formatter.memorySizeQuantity($0) }
        case .bytes: quantity = Int64(exactly: top.rounded()).flatMap { formatter.byteSizeQuantity($0) }
        case .bytesPerSecond: quantity = formatter.byteRateQuantity(bytesPerSecond: top)
        }
        return (quantity?.number ?? SightFormatter.placeholder, quantity?.unit)
    }
}

/// A chart drawn from its picture, and built again only when the picture changes (`View.equatable()`).
struct ChartDrawing: View, Equatable {
    let picture: ChartPicture

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride
    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.picture == rhs.picture
    }

    var body: some View {
        builds?.count(.chart)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: picture.title)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .frameProbe("chart.title")
            HStack(alignment: .top, spacing: DropdownLayout.axisGap) {
                plot
                    .frame(height: DropdownLayout.chartHeight)
                    .frameProbe("chart.plot")
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: picture.top)
                    Spacer(minLength: 0)
                    Text(verbatim: picture.zero)
                }
                .sightType(.micro)
                .foregroundStyle(SightColor.ink3)
                .frame(width: DropdownLayout.axisWidth, height: DropdownLayout.chartHeight, alignment: .trailing)
            }
            .padding(.top, DropdownLayout.titleGap)
            // The span's start, the legend centered in the room between, and "now", 12 apart, as are the keys (A7a;
            // A7b's 10 between keys is off the scale).
            HStack(spacing: SightSpacing.space3) {
                Text(verbatim: picture.start)
                    .sightType(.micro)
                    .foregroundStyle(SightColor.ink3)
                    .fixedSize()
                    .frameProbe("chart.start")
                HStack(spacing: SightSpacing.space3) {
                    ForEach(picture.lines.indices, id: \.self) { index in
                        ChartKey(label: picture.lines[index].label, line: picture.lines[index].style)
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
        .accessibilityLabel(picture.label)
        .accessibilityValue(picture.value)
    }

    /// The grid, then each series' lines on the shared scale.
    private var plot: some View {
        let width = Sparkline.Stroke.width(increasedContrast: increasedContrast(contrastOverride, system: contrast))
        return ZStack(alignment: .topLeading) {
            // The frame's grid: a line across the middle and one along the bottom, each 1 pt.
            Rectangle().fill(SightColor.line)
                .frame(height: HairlineDivider.width)
                .offset(y: DropdownLayout.chartHeight / 2 - HairlineDivider.width / 2)
            Rectangle().fill(SightColor.line)
                .frame(height: HairlineDivider.width)
                .offset(y: DropdownLayout.chartHeight - HairlineDivider.width)
            ForEach(picture.lines.indices, id: \.self) { index in
                let line = picture.lines[index]
                VitalChartShape(
                    lines: line.readings,
                    window: picture.window,
                    scale: picture.scale,
                    pixelsPerPoint: displayScale
                )
                .stroke(
                    line.style.color,
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: line.style.dash)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
