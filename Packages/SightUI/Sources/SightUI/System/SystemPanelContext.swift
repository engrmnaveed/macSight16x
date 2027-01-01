// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a panel's parts are worked out from: the overview (its moment, range and notices) and the formatter. The
/// panels themselves are built in `SystemPanelBuilders`.
struct SystemPanelContext {
    let overview: SystemOverview
    let formatter: SightFormatter

    /// A line of a chart with the name it has in words.
    typealias NamedLine = (label: String, line: SystemMetricLine)

    var now: Date {
        overview.now
    }

    var range: ChartRange {
        overview.range
    }

    var window: DateInterval {
        overview.window
    }

    private var lastMinute: DateInterval {
        DateInterval(start: now.addingTimeInterval(-60), end: now)
    }

    // MARK: Values and states

    /// A metric's value now, as the tiles read it.
    func readout(_ metric: VitalMetric) -> VitalReadout {
        VitalReadout(metric: metric, window: lastMinute, scale: .fraction, formatter: formatter)
    }

    /// What the source behind a panel says about whether it can read.
    func state(_ availabilities: [VitalAvailability]) -> SystemPanelModel.State {
        SystemPanelModel.State(availabilities)
    }

    /// The help tag of the values of metrics: why there is none, where the source gives a cause.
    func help(_ metrics: [VitalMetric]) -> String? {
        let helps = metrics.compactMap { readout($0).help }
        return helps.isEmpty ? nil : Array(Set(helps)).sorted().joined(separator: " ")
    }

    // MARK: Under the chart

    /// A caption applies to the whole chart only if all its lines say the same, including those with no note.
    static func caption(_ lines: [NamedLine], now: Date, formatter: SightFormatter) -> String? {
        let captions = lines.map { $0.line.note.caption(now: now, formatter: formatter) }
        if let first = captions.first, captions.allSatisfy({ $0 == first }) {
            return first
        }
        let named = zip(lines, captions).compactMap { entry, caption -> String? in
            guard let caption else { return nil }
            switch entry.line.note.missingHistory?.shown {
            case .since, .nothing:
                // These sentences explicitly describe "this chart", so cannot describe just one of its lines.
                return nil
            case .lastHour, nil:
                return VitalsText.listing([entry.label, caption])
            }
        }
        return named.isEmpty ? nil : named.joined(separator: "\n")
    }

    /// What is said under the chart of lines, and in its place when the panel's source cannot be read.
    func notes(
        _ lines: [NamedLine],
        state: SystemPanelModel.State,
        offlineLine: String? = nil
    ) -> SystemPanelModel.Notes {
        var cause: String?
        if case let .unavailable(reason) = state {
            cause = reason.map(VitalsText.unavailableHelp) ?? SystemText.notAvailable
        }
        return SystemPanelModel.Notes(
            caption: Self.caption(lines, now: now, formatter: formatter),
            hasBreaks: lines.contains { $0.line.note.hasBreaks },
            offlineLine: offlineLine,
            unavailableNote: cause
        )
    }

    /// The line the network panel adds while this Mac is offline: "No connection since 10:01 AM".
    var offlineLine: String? {
        var line: String?
        for case let .offline(since?) in overview.notices {
            line = SystemText.noConnectionSince(formatter.clockTime(since))
        }
        return line
    }

    // MARK: Words

    /// What VoiceOver and Audio Graphs get for a panel.
    func spoken(
        _ label: String,
        header: [String],
        lines: [NamedLine],
        scale: SparklineScale
    ) -> SystemPanelModel.Spoken {
        SystemPanelModel.Spoken(
            header: SystemSpoken.header(label, parts: header),
            chart: SystemSpoken.chart(label, lines: lines, range: range, now: now, formatter: formatter),
            audio: SystemChartDescriptor(
                title: VitalsText.listing([label, range.chartSpoken]),
                rangeName: range.chartSpoken,
                lines: lines.map { ($0.label, $0.line.drawn) },
                window: window,
                scale: scale,
                now: now,
                formatter: formatter
            )
        )
    }

    // MARK: Top users

    /// The list of the apps that use the most: skeleton rows while the panel's source has not answered yet, and until
    /// the per-process sampler's first pass.
    func users(
        _ list: Observed<SystemUserList>?,
        state: SystemPanelModel.State,
        caption: String? = nil
    ) -> SystemPanelModel.Users? {
        guard let list else { return nil }
        if state == .loading {
            return .notRead
        }
        switch list {
        case .unknown(.notReported): return .notRead
        case .unknown(.notCovered): return .unavailable
        case let .known(list):
            return .rows(list.rows.map { row($0, measure: list.measure) }, caption: caption)
        }
    }

    private func row(_ user: SystemPanelUser, measure: SystemUserList.Measure) -> SystemPanelModel.Row {
        let name = ProcessList.shownName(user.name)
        let figure = measure.figure.readout(user.figure, formatter: formatter)
        return SystemPanelModel.Row(
            id: user.id,
            name: name,
            isApp: user.id.isGroup,
            figure: figure,
            spoken: SystemSpoken.row(name: name, figure: figure)
        )
    }
}
