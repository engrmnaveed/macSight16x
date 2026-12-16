// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// An estimate of what drawing a dropdown in Glance costs, for NFR-1 (docs/engineering/views.md §6.4): the CPU and
/// memory dropdowns rendered whole into an image at 2× many times over, each time from a model one second later, with
/// the CPU time of the process counted. Each is drawn twice over: from the samples, whose lines hold a reading every
/// five seconds, and with lines of a reading every second, as the sampler's hour gives them in the app. A render into
/// an image lays out and draws everything again, where the app's window updates only what changed, so this is an upper
/// estimate of one update a second. It runs only when asked for, with the debug build (the sample data is debug only):
///
///     SIGHT_MEASURE=dropdown swift test --package-path Packages/SightUI --filter DropdownRenderCostTests
///
/// `SIGHT_MEASURE_RENDERS` sets how many renders of each are timed (300 by default).
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "dropdown"))
@MainActor
struct DropdownRenderCostTests {
    static var renders: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_RENDERS"].flatMap(Int.init) ?? 300
    }

    /// A chart line with a reading every second, from the sample line's reading every five seconds.
    static func everySecond(_ metric: VitalMetric) -> VitalMetric {
        let points = metric.series.points
        guard let first = points.first else { return metric }
        let seconds = (points.last?.time.timeIntervalSince(first.time) ?? 0).rounded()
        let dense = (0 ... Int(seconds)).map { second in
            VitalPoint(
                time: first.time.addingTimeInterval(Double(second)),
                reading: points[min(second / 5, points.count - 1)].reading
            )
        }
        return VitalMetric(
            unit: metric.unit,
            availability: metric.availability,
            series: VitalSeries(readInterval: 1, points: dense)
        )
    }

    /// A7a with its moment moved on by some seconds, so each render draws a model it has not drawn.
    static func cpu(after seconds: Int, dense: Bool) -> CPUDropdown {
        let base = DropdownSamples.cpu
        let line = { (metric: VitalMetric) in dense ? everySecond(metric) : metric }
        return CPUDropdown(
            usage: base.usage,
            user: line(base.user),
            system: line(base.system),
            cores: base.cores,
            loadAverages: base.loadAverages,
            coreCount: base.coreCount,
            bootTime: base.bootTime,
            topUsers: base.topUsers,
            now: base.now.addingTimeInterval(Double(seconds % 30) / 10)
        )
    }

    /// A7b with its moment moved on by some seconds.
    static func memory(after seconds: Int, dense: Bool) -> MemoryDropdown {
        let base = DropdownSamples.memory
        let line = { (metric: VitalMetric) in dense ? everySecond(metric) : metric }
        return MemoryDropdown(
            usedShare: base.usedShare,
            used: base.used,
            app: line(base.app),
            wired: line(base.wired),
            compressed: line(base.compressed),
            swapUsed: base.swapUsed,
            swapTotal: base.swapTotal,
            pressure: base.pressure,
            installed: base.installed,
            topUsers: base.topUsers,
            now: base.now.addingTimeInterval(Double(seconds % 30) / 10)
        )
    }

    static func render(_ dropdown: MetricDropdown) -> CGImage? {
        let view = DropdownPreviewFrame(scheme: .dark) {
            MetricDropdownView(dropdown, onBack: {})
        }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.cgImage
    }

    @Test(arguments: [false, true])
    func `drawing a dropdown once, measured`(dense: Bool) throws {
        let kinds: [(String, (Int) -> MetricDropdown)] = [
            ("CPU", { .cpu(Self.cpu(after: $0, dense: dense)) }),
            ("memory", { .memory(Self.memory(after: $0, dense: dense)) }),
        ]
        for (name, model) in kinds {
            // The models are made before the clock starts: only drawing is timed.
            let models = (0 ..< Self.renders).map(model)
            for index in 0 ..< 10 {
                _ = Self.render(model(index))
            }
            let before = try GlanceRenderCostTests.cpuSeconds()
            let clock = ContinuousClock()
            let start = clock.now
            var longest = Duration.zero
            for model in models {
                let began = clock.now
                #expect(Self.render(model) != nil)
                longest = max(longest, began.duration(to: clock.now))
            }
            let wall = start.duration(to: clock.now) / .seconds(1)
            let cpu = try GlanceRenderCostTests.cpuSeconds() - before
            print(String(
                format: "%@ dropdown render, debug build, 2×, lines read every %@, %d renders: CPU %.3f ms each,"
                    + " wall %.3f ms each, longest %.3f ms",
                name,
                dense ? "second" : "five seconds",
                models.count,
                cpu / Double(models.count) * 1000,
                wall / Double(models.count) * 1000,
                longest / .milliseconds(1)
            ))
        }
    }
}
