// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The two panels whose chart has two lines of rates, a solid one and a dashed one, with legend keys: network and
/// disk (B16).
extension SystemPanelContext {
    func network(_ panel: SystemNetworkPanel) -> SystemPanelModel {
        let received = readout(panel.received.now)
        let sent = readout(panel.sent.now)
        let state = state([panel.received.now.availability, panel.sent.now.availability])
        let lines = [(SystemText.receivedKey, panel.received), (SystemText.sentKey, panel.sent)]
        let chart = rateChart(panel.received, panel.sent, keys: (SystemText.receivedKey, SystemText.sentKey))
        return SystemPanelModel(
            id: .network,
            label: SystemText.network,
            state: state,
            header: SystemPanelModel.Header(
                rates: SystemPanelModel.Rates(received: received, sent: sent),
                help: help([panel.received.now, panel.sent.now])
            ),
            chart: chart,
            notes: notes([panel.received, panel.sent], state: state, offlineLine: offlineLine),
            spoken: spoken(
                SystemText.network,
                header: [
                    VitalsText.sentences([
                        VitalsText.listing([VitalsText.received, received.spoken]),
                        VitalsText.listing([VitalsText.sent, sent.spoken]),
                    ]),
                ],
                lines: lines,
                scale: chart.scale
            ),
            users: .sentence(SystemText.networkNoUsers)
        )
    }

    func disk(_ panel: SystemDiskPanel) -> SystemPanelModel {
        let value = readout(panel.free)
        let state = state([panel.free.availability])
        let bar = bar(free: panel.free, total: panel.total)
        // The volume's size is said only when it can be right: known, and no smaller than the free space.
        var total: SightFormatter.Quantity?
        if bar != nil, case let .known(bytes) = panel.total {
            total = formatter.byteSizeQuantity(bytes)
        }
        var detail: String?
        var spoken = [value.spoken]
        if value.hasValue {
            detail = total.map { SystemText.freeOf($0.text) } ?? SystemText.free
            spoken = [total.map { SystemText.freeOfSpoken(value.spoken, $0.spokenText) } ?? value.spoken]
        }
        let lines = [(SystemText.readKey, panel.read), (SystemText.writeKey, panel.write)]
        let chart = rateChart(
            panel.read,
            panel.write,
            keys: (keyLabel(SystemText.readKey, panel.read.now), keyLabel(SystemText.writeKey, panel.write.now))
        )
        return SystemPanelModel(
            id: .disk,
            label: SystemText.disk,
            state: state,
            header: SystemPanelModel.Header(value: value, detail: detail, bar: bar, help: help([panel.free])),
            chart: chart,
            notes: notes([panel.read, panel.write], state: state),
            spoken: self.spoken(
                SystemText.disk,
                header: spoken + (bar.map { [$0.spoken.value] } ?? []),
                lines: lines,
                scale: chart.scale
            ),
            users: users(panel.users, state: state)
        )
    }

    /// A chart of two rates on one scale: the first solid, the second dashed, each with its key.
    private func rateChart(
        _ first: SystemMetricLine,
        _ second: SystemMetricLine,
        keys: (first: String, second: String)
    ) -> SystemPanelModel.Chart {
        let metrics = [first.drawn, second.drawn]
        return SystemPanelModel.Chart(
            lines: [
                SystemChartLine(metric: metrics[0], style: .first),
                SystemChartLine(metric: metrics[1], style: .second),
            ],
            scale: SparklineScale.chart(by: metrics, in: window),
            keys: [
                SystemChartKey(label: keys.first, state: ChartKeyState(metric: first.now, at: now), style: .first),
                SystemChartKey(label: keys.second, state: ChartKeyState(metric: second.now, at: now), style: .second),
            ]
        )
    }

    /// A legend key that carries its value now ("Read 18 MB/s"), or its name alone while it has none.
    private func keyLabel(_ name: String, _ metric: VitalMetric) -> String {
        guard case let .value(reading) = metric.state(at: now), let rate = metric.unit.value(of: reading) else {
            return name
        }
        return SystemText.keyWithValue(name, formatter.byteRate(bytesPerSecond: rate))
    }

    /// The bar of used space: free and size both known, free no more than the size.
    private func bar(free: VitalMetric, total: Observed<Int64>) -> SystemPanelModel.Bar? {
        guard case let .value(reading) = free.state(at: now), let space = free.unit.value(of: reading),
              case let .known(bytes) = total, bytes > 0, space <= Double(bytes),
              let usedBytes = Int64(exactly: (Double(bytes) - space).rounded()),
              let used = formatter.byteSizeQuantity(usedBytes), let whole = formatter.byteSizeQuantity(bytes)
        else { return nil }
        return SystemPanelModel.Bar(
            used: (Double(bytes) - space) / Double(bytes),
            spoken: SystemSpoken.diskBar(used: used.spokenText, total: whole.spokenText)
        )
    }
}
