// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals

/// Capabilities, facts and samples for Glance's tests.
enum GlanceTable {
    /// The meter's three sources and a battery, on the live rules.
    static let laptop: [MetricSourceID: SourceCapabilities] = {
        var table = ScriptedProvider.meterTable
        table[BatteryMetric.source] = SourceCapabilities(
            coverage: [BatteryMetric.charge: .exact],
            rule: SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))
        )
        table[DiskSpaceMetrics.source] = disk
        return table
    }()

    /// The meter's three sources and no battery.
    static let desktop: [MetricSourceID: SourceCapabilities] = {
        var table = laptop
        table[BatteryMetric.source] = .unavailable(.hardwareAbsent)
        return table
    }()

    static let disk = SourceCapabilities(
        coverage: Dictionary(uniqueKeysWithValues: DiskSpaceMetrics.all.map { ($0, .exact) }),
        rule: DiskSpaceMetrics.rule
    )

    static let startup = MetricInstance.named(ObservedString("startup-volume"))
    static let external = MetricInstance.named(ObservedString("external-volume"))

    /// The startup volume and an external one, made up for the tests.
    static let volumes = DiskSpaceFacts(volumes: [
        DiskVolume(
            instance: startup,
            name: .known(ObservedString("Startup")),
            isStartup: .known(true),
            isInternal: .known(true),
            isRemovable: .known(false),
            isLocal: true
        ),
        DiskVolume(
            instance: external,
            name: .known(ObservedString("External")),
            isStartup: .known(false),
            isInternal: .known(false),
            isRemovable: .known(true),
            isLocal: true
        ),
    ])

    static func diskSample(
        at time: Date,
        available: Double,
        total: Double,
        instance: MetricInstance = startup
    ) -> MetricSample {
        MetricSample(source: DiskSpaceMetrics.source, time: time, readings: [
            MetricID(DiskSpaceMetrics.available, instance: instance): .known(available),
            MetricID(DiskSpaceMetrics.total, instance: instance): .known(total),
        ])
    }
}

/// What a model's tiles show, as text, for comparing with the copy guide.
enum GlanceTileText {
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "UTC") ?? .gmt
    )

    /// Every value shown, tile by tile, received before sent.
    static func shown(_ model: GlanceVitalsModel) -> [String] {
        shown(model.tiles, in: model.window)
    }

    /// The same of tiles that stand elsewhere.
    static func shown(_ tiles: [GlanceVitalsTile], in window: DateInterval) -> [String] {
        tiles.flatMap { $0.readouts(in: window, formatter: formatter) }.map { readout in
            switch readout.shown {
            case let .text(text): text
            case let .quantity(quantity): quantity.text
            case let .word(word): word
            case .invalid: "—"
            case .placeholderBlock: "[not read yet]"
            }
        }
    }

    /// Every trend, tile by tile, received before sent.
    static func trends(_ model: GlanceVitalsModel) -> [VitalTrend?] {
        model.tiles.flatMap { $0.readouts(in: model.window, formatter: formatter) }.map(\.trend)
    }

    /// The metrics a tile shows.
    static func metrics(_ tile: GlanceVitalsTile) -> [VitalMetric] {
        switch tile.content {
        case let .single(metric): [metric]
        case let .receivedAndSent(received, sent): [received, sent]
        case let .valueWithLine(value, _): [value]
        }
    }
}
