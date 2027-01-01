// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the parts of the System overview that are put together from more than one piece (the
/// plan's §8; copy guide §5). The views attach these and compose nothing themselves, so every label, value and hint is
/// pinned word for word by a test that calls the function (`SystemTextTests`). Whether a view attaches the right one
/// is checked in the accessibility pass (M1-17).
enum SystemSpoken {
    /// A panel's header as one heading: its name, then its value and its second line ("CPU", "23%, load 2.41").
    static func header(_ label: String, parts: [String]) -> SpokenElement {
        SpokenElement(label: label, value: VitalsText.listing(parts))
    }

    /// A chart: its name and range ("CPU, last hour"), then each line's value now and its highest point in the range,
    /// then its breaks with their times.
    ///
    /// The value now is read from the sampler's own readings (`SystemMetricLine.now`), the highest point from what the
    /// chart draws. A chart of two lines names each ("Received, 4.2 megabytes per second, highest …"); a chart of one
    /// does not repeat the panel's name.
    static func chart(
        _ name: String,
        lines: [(label: String, line: SystemMetricLine)],
        range: ChartRange,
        now: Date,
        formatter: SightFormatter
    ) -> SpokenElement {
        let window = range.window(endingAt: now)
        let lastMinute = DateInterval(start: now.addingTimeInterval(-60), end: now)
        let phrases = lines.map { item in
            let value = VitalReadout(
                metric: item.line.now,
                window: lastMinute,
                scale: .fraction,
                formatter: formatter
            ).spoken
            var parts = lines.count > 1 ? [item.label, value] : [value]
            let runs = SystemChartGeometry.runs(of: item.line.drawn, in: window)
            if let peak = runs.joined().max(by: { $0.value < $1.value }),
               let (_, spoken) = VitalReadout.written(peak.value, item.line.now.unit, formatter, compactRates: false)
            {
                // Today it is "at 9:14 AM"; another day carries its day: "yesterday at 9:02 AM".
                parts.append(
                    formatter.calendar.isDate(peak.time, inSameDayAs: now)
                        ? SystemText.highest(spoken, at: formatter.clockTime(peak.time))
                        : SystemText.highest(
                            spoken,
                            onAnotherDay: ChartText.moment(peak.time, now: now, formatter: formatter)
                        )
                )
            }
            return VitalsText.listing(parts)
        }
        var seen: [String] = []
        for item in lines {
            if let breaks = item.line.note.spokenBreaks(now: now, formatter: formatter), !seen.contains(breaks) {
                seen.append(breaks)
            }
        }
        return SpokenElement(
            label: VitalsText.listing([name, range.chartSpoken]),
            value: ([VitalsText.sentences(phrases)] + seen).joined(separator: " ")
        )
    }

    /// A row of a panel's list: the app's name, then its figure ("Xcode", "5%").
    static func row(name: String, figure: VitalReadout) -> SpokenElement {
        SpokenElement(label: name, value: figure.spoken)
    }

    /// A row of the Sensors panel: its name, then its figure ("SSD", "41 degrees Celsius"), and after a power how long
    /// it is an average over ("Processor", "6.1 watts over 30 seconds"). A power without a value has no period.
    static func reading(name: String, figure: VitalReadout, period: String?) -> SpokenElement {
        guard let period, figure.hasValue else {
            return SpokenElement(label: name, value: figure.spoken)
        }
        return SpokenElement(label: name, value: SystemText.averaged(figure.spoken, period))
    }

    /// A row of the table: its name, then how many processes it has and each figure with its label
    /// ("Claude Code", "4 processes, CPU 9%, memory 1.4 gigabytes, power 1.4 watts").
    ///
    /// The CPU detail's table has no memory column, so what is drawn is what is read: `includesMemory` is `false`
    /// there. Its bar is a share of the CPU in use, which is read after the CPU figure when there is one ("CPU 9%, 39%
    /// of CPU in use", the words of the dropdowns' rows): `cpuShare` is that share, from 0 to 1.
    static func tableRow(
        name: String,
        processCount: Int?,
        figures: SystemFigures,
        formatter: SightFormatter,
        includesMemory: Bool = true,
        cpuShare: Double? = nil
    ) -> SpokenElement {
        var parts: [String] = []
        if let processCount {
            parts.append(SystemText.processCount(formatter.count(processCount), isOne: processCount == 1))
        }
        let share = cpuShare.map { formatter.spokenPercent(fraction: $0) }
        return SpokenElement(
            label: name,
            value: VitalsText.listing(parts + labeled(figures, includesMemory: includesMemory, cpuShare: share))
        )
    }

    /// A process under an open app: its name, then its pid from 16× and each figure with its label ("node", "PID
    /// 47102, CPU 6%, memory 820 megabytes, power 2.1 watts").
    static func process(
        name: String,
        pid: String?,
        figures: SystemFigures,
        includesMemory: Bool = true
    ) -> SpokenElement {
        SpokenElement(
            label: name,
            value: VitalsText.listing((pid.map { [$0] } ?? []) + labeled(figures, includesMemory: includesMemory))
        )
    }

    /// The figures, each with its label; the CPU figure with the share of CPU in use its bar shows, when it has one.
    private static func labeled(
        _ figures: SystemFigures,
        includesMemory: Bool = true,
        cpuShare: String? = nil
    ) -> [String] {
        var parts = [
            SystemText.cpuFigure(DropdownText.rowSpoken(figures.cpu.spoken, share: cpuShare, of: .cpu)),
        ]
        if includesMemory {
            parts.append(SystemText.memoryFigure(figures.memory.spoken))
        }
        parts.append(SystemText.powerFigure(figures.power.spoken))
        return parts
    }

    /// The disk's bar of used space: "582 gigabytes used of 994 gigabytes".
    static func diskBar(used: String, total: String) -> SpokenElement {
        SpokenElement(label: SystemText.disk, value: SystemText.usedOf(used, total))
    }
}
