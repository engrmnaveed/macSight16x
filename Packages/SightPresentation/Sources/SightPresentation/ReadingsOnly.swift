// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The live sampler as the app and the store's feed get it: what `VitalsProvider` asks for, and nothing else
/// (docs/engineering/architecture.md §6.4). The sampler can also erase its hour, and handed out itself it would do so
/// for whoever casts what they read from. Only the wiring has the sampler, and erases through one door
/// (`VitalsWiring.erase(_:)`).
struct ReadingsOnly: VitalsProvider {
    /// Where the readings come from: for this package's tests, which ask whether two of these read the same one.
    let source: any VitalsProvider

    func capabilities() async -> [MetricSourceID: SourceCapabilities] {
        await source.capabilities()
    }

    func latestSample(of id: MetricSourceID) async -> MetricSample? {
        await source.latestSample(of: id)
    }

    func metrics(of id: MetricSourceID) async -> Set<MetricID> {
        await source.metrics(of: id)
    }

    func latest(of metric: MetricID) async -> MetricPoint? {
        await source.latest(of: metric)
    }

    func points(of metric: MetricID, since date: Date) async -> [MetricPoint] {
        await source.points(of: metric, since: date)
    }

    func points(of metric: MetricID, last limit: Int) async -> [MetricPoint] {
        await source.points(of: metric, last: limit)
    }

    func gaps(of id: MetricSourceID, since date: Date) async -> [ObservationGap] {
        await source.gaps(of: id, since: date)
    }

    func chartPoints(of metric: MetricID, startingAt start: Date) async -> [MetricPoint] {
        await source.chartPoints(of: metric, startingAt: start)
    }

    func chartGaps(of id: MetricSourceID, startingAt start: Date) async -> [ObservationGap] {
        await source.chartGaps(of: id, startingAt: start)
    }

    func facts<Facts: VitalsFacts>(_ type: Facts.Type) async -> Observed<Facts> {
        await source.facts(type)
    }

    func updates() async -> AsyncStream<VitalsUpdate> {
        await source.updates()
    }

    func setAttention(_ attention: VitalsAttention) async {
        await source.setAttention(attention)
    }
}
