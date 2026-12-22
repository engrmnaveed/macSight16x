// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The network, disk and battery dropdowns keep the rule of the first two (docs/engineering/views.md §6.10): over a
/// minute of live models, one a second, each part is built only when what it shows changes. The expected changes are
/// worked out here from the models, not from the views.
extension DropdownRedrawTests {
    static func value(_ metric: VitalMetric, at now: Date) -> VitalReadout {
        .dropdownValue(metric, at: now, formatter: formatter)
    }

    /// The rates move every second, so the header does; the chart moves once a step; the address never.
    @Test func `over a minute each part of the network dropdown is built only when what it shows changes`() {
        let models = (0 ... 60).map(LiveDropdown.network(at:))
        let updates = Self.updates(models.map { AnyView(MetricDropdownView(.network($0), onBack: {})) })
        let changed = Self.changed(models.count, [
            (.chart, { index in
                let model = models[index]
                return AnyHashable(Self.picture([
                    ChartSeries(label: NetworkDropdownText.received, metric: model.received, line: .solid),
                    ChartSeries(label: NetworkDropdownText.sent, metric: model.sent, line: .dashed),
                ], window: model.window))
            }),
            (.header, { index in
                let model = models[index]
                return AnyHashable([Self.value(model.received, at: model.now), Self.value(model.sent, at: model.now)])
            }),
            (.privateAddress, { AnyHashable(models[$0].privateAddress) }),
        ])
        Self.check(updates, changed: changed)
        #expect(changed.count { $0.contains(.chart) } == 10)
        #expect(changed.count { $0.contains(.privateAddress) } == 0)
    }

    /// The volumes' space is read every ten seconds and the rates every second: the rows of volumes are built after a
    /// read of the space, the row of rates every second, the top users once a pass.
    @Test func `over a minute each part of the disk dropdown is built only when what it shows changes`() {
        let models = (0 ... 60).map(LiveDropdown.disk(at:))
        let updates = Self.updates(models.map { AnyView(MetricDropdownView(.disk($0), onBack: {})) })
        let changed = Self.changed(models.count, [
            (.chart, { AnyHashable(Self.picture(models[$0].chartSeries, window: models[$0].window)) }),
            (.header, { AnyHashable(Pair(
                models[$0].headerReadout(Self.formatter),
                models[$0].detail(Self.formatter)
            )) }),
            (.volumes, { index in
                guard case let .known(volumes) = models[index].volumes else { return AnyHashable(index) }
                return AnyHashable(volumes.map { $0.space(window: models[index].window, formatter: Self.formatter) })
            }),
            (.rates, { AnyHashable(models[$0].rateRows(Self.formatter)) }),
            (.topUsers, { AnyHashable(models[$0].topUsers) }),
        ])
        Self.check(updates, changed: changed)
        #expect(changed.count { $0.contains(.chart) } == 10)
        #expect(changed.count { $0.contains(.volumes) } == 6)
        #expect(changed.count { $0.contains(.topUsers) } == 30)
    }

    /// The battery is read every five seconds: its header and its rows are built when the percentage or the estimate
    /// changes, a few times in the minute.
    @Test func `over a minute each part of the battery dropdown is built only when what it shows changes`() {
        let models = (0 ... 60).map(LiveDropdown.battery(at:))
        let updates = Self.updates(models.map { AnyView(MetricDropdownView(.battery($0), onBack: {})) })
        let changed = Self.changed(models.count, [
            (.chart, { index in
                let model = models[index]
                return AnyHashable(Self.picture(
                    [ChartSeries(label: BatteryDropdownText.charge, metric: model.charge, line: .neutral)],
                    window: model.window
                ))
            }),
            (.header, { AnyHashable(Pair(
                models[$0].chargeReadout(Self.formatter),
                models[$0].detail(Self.formatter)
            )) }),
            (.batteryRows, { AnyHashable(models[$0].rows(Self.formatter)) }),
            (.topUsers, { AnyHashable(models[$0].topUsers) }),
        ])
        Self.check(updates, changed: changed)
        #expect(changed.count { $0.contains(.chart) } == 10)
        #expect((1 ... 5).contains(changed.count { $0.contains(.batteryRows) }))
        #expect(changed.count { $0.contains(.topUsers) } == 30)
    }

    /// The three headers' values and the rows' are those of the full readout, without the trend no dropdown shows, in
    /// every state a metric can be in.
    @Test func `the network, disk and battery values draw and read as the full readout does`() {
        let now = VitalsFixture.now.addingTimeInterval(0.5)
        for (name, metric) in Self.states {
            let full = VitalReadout(
                metric: metric,
                window: DropdownSpan.lastHour.window(endingAt: now),
                scale: .fraction,
                formatter: Self.formatter
            ).withoutTrend
            let network = NetworkDropdown(
                received: metric,
                sent: metric,
                isOffline: false,
                ports: .unknown(.notReported),
                now: now
            )
            #expect(network.rates(Self.formatter) == DropdownRates(received: full, sent: full), "\(name)")
            let disk = DiskDropdown(
                read: metric,
                write: metric,
                volumes: .unknown(.notReported),
                topUsers: .unknown(.notReported),
                now: now
            )
            #expect(disk.rateRows(Self.formatter).map(\.readout) == [full, full], "\(name)")
            guard metric.unit == .fraction else { continue }
            let battery = BatteryDropdown(
                charge: metric,
                state: .full,
                maximumCapacity: metric,
                topUsers: .unknown(.notReported),
                now: now
            )
            #expect(battery.chargeReadout(Self.formatter) == full, "\(name)")
            if metric.availability == .available {
                #expect(battery.rows(Self.formatter).map(\.readout) == [full], "\(name)")
            }
        }
    }
}
