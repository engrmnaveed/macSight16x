// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The four panels whose chart is one neutral line of a share: CPU, memory, battery and GPU (B16). Their values, second
/// lines and words are what differ.
extension SystemPanelContext {
    /// The frame's list of the apps that use the GPU most has no source yet, so the panel is its header and chart.
    func gpu(_ panel: SystemGPUPanel) -> SystemPanelModel {
        neutral(.gpu, label: SystemText.gpu, line: panel.usage, detail: (shown: nil, spoken: nil), users: nil)
    }

    func cpu(_ panel: SystemCPUPanel) -> SystemPanelModel {
        var detail: String?
        if case let .value(reading) = panel.load.state(at: now), let load = panel.load.unit.value(of: reading) {
            detail = SystemText.load(formatter.loadAverage(load))
        }
        return neutral(
            .cpu,
            label: SystemText.cpu,
            line: panel.usage,
            detail: (shown: detail, spoken: detail),
            users: panel.users,
            opensDetail: true
        )
    }

    func memory(_ panel: SystemMemoryPanel) -> SystemPanelModel {
        var shown: [String] = []
        var spoken: [String] = []
        if case let .known(bytes) = panel.installed, bytes > 0,
           let quantity = formatter.installedMemoryQuantity(bytes)
        {
            shown.append(SystemText.installed(quantity.text))
            spoken.append(SystemText.installed(quantity.spokenText))
        }
        if let level = pressureWords(panel.pressure) {
            spoken.append(SystemText.pressure(level))
            // "Not reported yet" is the usual state for most of a session (the system reports a level only when it
            // changes), so it is read but not drawn: the header keeps to one line.
            if panel.pressure != .notReadYet {
                shown.append(SystemText.pressure(level))
            }
        }
        return neutral(
            .memory,
            label: SystemText.memory,
            line: panel.usage,
            detail: (
                shown: shown.isEmpty ? nil : shown.joined(separator: SystemText.clauseSeparator),
                spoken: spoken.isEmpty ? nil : spoken.joined(separator: ", ")
            ),
            users: panel.users
        )
    }

    func battery(_ panel: SystemBatteryPanel) -> SystemPanelModel {
        let detail = timeLine(panel.timeLine)
        return neutral(
            .battery,
            label: SystemText.battery,
            line: panel.charge,
            detail: (shown: detail, spoken: detail),
            users: panel.users,
            usersCaption: SystemText.power
        )
    }

    /// A panel of one neutral line on a share, with its value and a second line.
    private func neutral(
        _ kind: SystemPanelKind,
        label: String,
        line: SystemMetricLine,
        detail: (shown: String?, spoken: String?),
        users: Observed<SystemUserList>?,
        usersCaption: String? = nil,
        opensDetail: Bool = false
    ) -> SystemPanelModel {
        let value = readout(line.now)
        let state = state([line.now.availability])
        return SystemPanelModel(
            id: kind,
            label: label,
            state: state,
            header: SystemPanelModel.Header(
                value: value,
                detail: detail.shown,
                help: help([line.now])
            ),
            chart: SystemPanelModel.Chart(
                lines: [SystemChartLine(metric: line.drawn, style: .neutral)],
                scale: .fraction
            ),
            notes: notes([(label, line)], state: state),
            spoken: spoken(
                label,
                header: [value.spoken] + (detail.spoken.map { [$0] } ?? []),
                lines: [(label, line)],
                scale: .fraction
            ),
            users: self.users(users, state: state, caption: usersCaption),
            opensDetail: opensDetail
        )
    }

    /// The pressure level in lowercase words after "pressure", or `nil` where it says nothing: a source that cannot
    /// report it, or whose last read gave nothing.
    private func pressureWords(_ pressure: MemoryPressureState) -> String? {
        switch pressure {
        case .normal: SystemText.pressureNormal
        case .elevated: SystemText.pressureElevated
        case .high: SystemText.pressureHigh
        case .notReadYet: SystemText.pressureNotReported
        case .unavailable, .noReading: nil
        }
    }

    /// The battery's second line, or `nil` where it has nothing to say: the time is not estimated yet, or cannot be
    /// right.
    private func timeLine(_ line: SystemBatteryLine) -> String? {
        switch line {
        case let .timeLeft(.known(seconds)):
            duration(seconds).map(SystemText.timeLeft)
        case let .untilFull(.known(seconds)):
            duration(seconds).map(SystemText.untilFull)
        case .timeLeft, .untilFull, .none:
            nil
        }
    }

    private func duration(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int64.max) / 2 else { return nil }
        return formatter.duration(.seconds(seconds))
    }
}
