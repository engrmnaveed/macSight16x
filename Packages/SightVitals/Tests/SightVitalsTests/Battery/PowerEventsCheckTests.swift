// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// A check for a person on a Mac with a battery: does a plug or unplug reach the sampler within a second, through
/// the power source notification? It needs someone to unplug and replug the adapter while it runs, so it runs only
/// when asked for (docs/engineering/vitals/battery.md §9):
///
///     SIGHT_MEASURE=power-events swift test --package-path Packages/SightVitals --filter PowerEventsCheckTests
///
/// `SIGHT_MEASURE_SECONDS` sets how long it runs (120 by default). It prints one line for each sample: the second
/// since the start, the source, and the supply or the battery's state. It reads this Mac, and prints nothing else.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "power-events"))
struct PowerEventsCheckTests {
    @Test func `each power sample is printed while a person plugs and unplugs the adapter`() async throws {
        let seconds = ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 120
        let sampler = VitalsSampler(sources: [PowerSource(), BatterySource()])
        let updates = await sampler.updates()
        let start = ContinuousClock.now
        let run = Task { await sampler.run() }
        print("Nobody is watching: the sources' own reads are a minute apart. Unplug the adapter, wait ten seconds,")
        print("plug it back in, and do it once more. Each change should show within about a second.")
        let printer = Task {
            for await update in updates {
                guard case let .sampled(sample) = update else { continue }
                let second = start.duration(to: .now) / .seconds(1)
                let figure = sample.source == PowerMetric.source
                    ? ("supply", sample.readings[MetricID(PowerMetric.supply)])
                    : ("state", sample.readings[MetricID(BatteryMetric.state)])
                let value = figure.1.flatMap { reading -> Double? in
                    guard case let .known(value) = reading else { return nil }
                    return value
                }
                print(String(
                    format: "%7.1f s  %@  %@ %@",
                    second,
                    sample.source.text,
                    figure.0,
                    value.map { String(format: "%.0f", $0) } ?? "unknown"
                ))
            }
        }
        try await Task.sleep(for: .seconds(seconds))
        run.cancel()
        await run.value
        printer.cancel()
    }
}
