// SPDX-License-Identifier: Apache-2.0

import Accessibility
import Foundation
import SightCore
import SwiftUI

/// A System chart for Audio Graphs (the plan's §3): each line's readings as a series over the range, each run of
/// readings between two breaks its own series, so the sound never joins across a break.
///
/// The readings are the ones the chart draws, thinned to a few for each second the graph plays: Audio Graphs plays the
/// whole range in a few seconds. Times are read as clock times, values as VoiceOver reads them.
struct SystemChartDescriptor: AXChartDescriptorRepresentable {
    /// The chart's name and range, as VoiceOver reads them: "CPU, last hour".
    let title: String
    /// What the horizontal axis is called: the range, "last hour".
    let rangeName: String
    let lines: [(name: String, metric: VitalMetric)]
    let window: DateInterval
    let scale: SparklineScale
    let now: Date
    let formatter: SightFormatter

    /// The columns the readings are thinned to: at most four readings in each.
    static let columns = 48

    func makeChartDescriptor() -> AXChartDescriptor {
        let start = window.start
        let time = AXNumericDataAxisDescriptor(
            title: rangeName,
            range: 0 ... max(window.duration, 1),
            gridlinePositions: []
        ) { seconds in
            ChartText.moment(start.addingTimeInterval(seconds), now: now, formatter: formatter)
        }
        let unit = lines.first?.metric.unit ?? .fraction
        let value = AXNumericDataAxisDescriptor(
            title: title,
            range: 0 ... scale.top,
            gridlinePositions: []
        ) { value in
            VitalReadout.written(value, unit, formatter, compactRates: false)?.1 ?? ""
        }
        let series = lines.flatMap { item in
            SystemChartGeometry.readings(of: item.metric, in: window, columns: Self.columns).map { run in
                AXDataSeriesDescriptor(
                    name: item.name,
                    isContinuous: true,
                    dataPoints: run.map {
                        AXDataPoint(x: $0.time.timeIntervalSince(start), y: min(max($0.value, 0), scale.top))
                    }
                )
            }
        }
        return AXChartDescriptor(
            title: title,
            summary: nil,
            xAxis: time,
            yAxis: value,
            additionalAxes: [],
            series: series
        )
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let fresh = makeChartDescriptor()
        descriptor.title = fresh.title
        descriptor.xAxis = fresh.xAxis
        descriptor.yAxis = fresh.yAxis
        descriptor.series = fresh.series
    }
}
