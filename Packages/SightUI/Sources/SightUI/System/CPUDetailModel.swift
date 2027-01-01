// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What the CPU detail draws and says, worked out from its input and the formatter, so the words and the numbers are
/// checked by tests that never draw (`CPUDetailModelTests`) and the views only draw them.
struct CPUDetailModel {
    /// The big number and the rows under it (B17: "CPU now").
    struct Now {
        /// The big number: usage now.
        let usage: VitalReadout
        /// "of 12 cores", or `nil` for a count that is not known or cannot be right (never "of 0 cores").
        let ofCores: String?
        let user: VitalReadout
        let system: VitalReadout
        /// The load averages over 1, 5 and 15 minutes; one entry when all three are in the same state without a value,
        /// which is said once (as the dropdown's are).
        let loads: [VitalReadout]
        let uptime: VitalReadout
        /// The big number and its second line as one heading: "CPU", "23%, 12 cores".
        let heading: SpokenElement
        let userSpoken: SpokenElement
        let systemSpoken: SpokenElement
        let loadSpoken: SpokenElement
        let uptimeSpoken: SpokenElement
        /// The help tag of the big number when the source gives a cause for there being none.
        let help: String?
    }

    /// Each core's bar (B17: "Per-core use").
    struct Cores {
        /// Each core's share now, in the kernel's order; `nil` for a core with no reading now.
        let values: [Double?]
        let spoken: SpokenElement
    }

    /// The history chart and what stands around it.
    struct History {
        /// "Last hour".
        let title: String
        /// The legend: User, solid, and System, dashed.
        let keys: [SystemChartKey]
        let lines: [SystemChartLine]
        /// "Peak 71% at 9:14 AM", or `nil` when no reading in the range is known.
        let peak: String?
        /// History missing from the peak or the plotted lines, said once when all agree.
        let caption: String?
        /// Whether any line has a break.
        let hasBreaks: Bool
        /// The five time labels under the chart, the last "now".
        let axis: [ChartAxisLabel]
        let spoken: SpokenElement
        /// The chart for Audio Graphs.
        let audio: SystemChartDescriptor
    }

    /// What the source of usage, user and system time says about whether it can read.
    let state: SystemPanelModel.State
    /// The window the chart draws: the range, ending now.
    let window: DateInterval
    let now: Now
    let cores: Cores
    let history: History
    /// The table of top users, or `nil` when there is no per-process provider.
    let table: SystemTableModel?
    /// The sentence in the chart's place when the source cannot be read: the cause, or "Not available."
    let unavailableNote: String?
    let isCollecting: Bool

    /// The model for what the detail holds.
    init(_ detail: CPUDetail, formatter: SightFormatter) {
        let state = SystemPanelModel.State([
            detail.usage.now.availability, detail.user.now.availability, detail.system.now.availability,
        ])
        self.state = state
        window = detail.window
        if case let .unavailable(reason) = state {
            unavailableNote = reason.map(VitalsText.unavailableHelp) ?? SystemText.notAvailable
        } else {
            unavailableNote = nil
        }
        isCollecting = detail.isCollecting
        now = Self.makeNow(detail, formatter: formatter)
        cores = Self.makeCores(detail, formatter: formatter)
        history = Self.makeHistory(detail, formatter: formatter)
        table = detail.topUsers.map {
            SystemTableModel(
                $0,
                formatter: formatter,
                kind: .cpuDetail(inUse: detail.usage.now.currentValue(at: detail.now))
            )
        }
    }

    // MARK: Building the parts

    /// The big number and the rows under it.
    private static func makeNow(_ detail: CPUDetail, formatter: SightFormatter) -> Now {
        let lastMinute = DateInterval(start: detail.now.addingTimeInterval(-60), end: detail.now)
        func readout(_ metric: VitalMetric) -> VitalReadout {
            VitalReadout(metric: metric, window: lastMinute, scale: .fraction, formatter: formatter)
        }
        let usage = readout(detail.usage.now)
        let user = readout(detail.user.now)
        let system = readout(detail.system.now)
        let (ofCores, coresSpoken) = coreCount(detail.coreCount, formatter: formatter)
        let shownLoads = loads(detail.loadAverages.map(readout))
        let shownUptime = uptime(bootTime: detail.bootTime, now: detail.now, formatter: formatter)
        return Now(
            usage: usage,
            ofCores: ofCores,
            user: user,
            system: system,
            loads: shownLoads,
            uptime: shownUptime,
            heading: SpokenElement(
                label: VitalsText.cpu,
                value: VitalsText.listing([usage.spoken] + (coresSpoken.map { [$0] } ?? []))
            ),
            userSpoken: SpokenElement(label: DropdownText.user, value: user.spoken),
            systemSpoken: SpokenElement(label: DropdownText.system, value: system.spoken),
            loadSpoken: DropdownSpoken.loadAverages(shownLoads),
            uptimeSpoken: SpokenElement(label: DropdownText.uptime, value: shownUptime.spoken),
            help: usage.help
        )
    }

    /// Each core's share now. No cores at all is not "0 cores": the source has not given them yet.
    private static func makeCores(_ detail: CPUDetail, formatter: SightFormatter) -> Cores {
        let values = detail.cores.map { $0.currentValue(at: detail.now) }
        return Cores(
            values: values,
            spoken: values.isEmpty
                ? SpokenElement(label: DropdownText.cores, value: VitalsText.notReadYetSpoken)
                : DropdownSpoken.cores(values, formatter: formatter)
        )
    }

    /// The chart, its keys, its labels and what it says about history it cannot draw. A source that cannot be read
    /// draws
    /// no line (`VitalMetric.lines(in:)`), so it names no peak.
    private static func makeHistory(_ detail: CPUDetail, formatter: SightFormatter) -> History {
        let moment = detail.now
        let lines: [(label: String, line: SystemMetricLine)] = [
            (DropdownText.user, detail.user), (DropdownText.system, detail.system),
        ]
        return History(
            title: detail.range.chartTitle,
            keys: [
                SystemChartKey(
                    label: DropdownText.user,
                    state: ChartKeyState(metric: detail.user.now, at: moment),
                    style: .first
                ),
                SystemChartKey(
                    label: DropdownText.system,
                    state: ChartKeyState(metric: detail.system.now, at: moment),
                    style: .second
                ),
            ],
            lines: [
                SystemChartLine(metric: detail.user.drawn, style: .first),
                SystemChartLine(metric: detail.system.drawn, style: .second),
            ],
            peak: peak(
                of: detail.usage, covering: (detail.user, detail.system), in: detail.window,
                now: moment, formatter: formatter
            ),
            caption: SystemPanelContext.caption(
                [(VitalsText.cpu, detail.usage)] + lines,
                now: moment,
                formatter: formatter
            ),
            hasBreaks: detail.usage.note.hasBreaks || lines.contains { $0.line.note.hasBreaks },
            axis: detail.range.axisLabels(endingAt: moment, formatter: formatter),
            spoken: SystemSpoken.chart(
                VitalsText.cpu,
                lines: lines,
                range: detail.range,
                now: moment,
                formatter: formatter
            ),
            audio: SystemChartDescriptor(
                title: VitalsText.listing([VitalsText.cpu, detail.range.chartSpoken]),
                rangeName: detail.range.chartSpoken,
                lines: lines.map { ($0.label, $0.line.drawn) },
                window: detail.window,
                scale: .fraction,
                now: moment,
                formatter: formatter
            )
        )
    }

    // MARK: Rules of the parts

    /// The count as the second line of the big number and as VoiceOver reads it in the heading ("12 cores"): none for
    /// a count that is not known or cannot be right.
    static func coreCount(_ count: Observed<Int>, formatter: SightFormatter) -> (shown: String?, spoken: String?) {
        guard case let .known(number) = count, number > 0 else { return (nil, nil) }
        let formatted = formatter.count(number)
        return (
            CPUDetailText.ofCores(formatted, isOne: number == 1),
            DropdownText.coreCount(formatted, isOne: number == 1)
        )
    }

    /// The load averages as drawn: all three, or one when they share a state without a value, which is said once.
    /// With none at all (a source that has not given them) it is one "not read yet".
    static func loads(_ readouts: [VitalReadout]) -> [VitalReadout] {
        guard let first = readouts.first else {
            return [VitalReadout(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)]
        }
        let shared = readouts.allSatisfy { $0.shown == first.shown } && !readouts.contains { $0.hasValue }
        return shared ? [first] : readouts
    }

    /// Longer than any Mac has run: an uptime past it cannot be right (a thousand years).
    static let longestUptime: TimeInterval = 1000 * 365 * 86400

    /// The time from the boot time to now, through the formatter ("6 days"), or what stands in its place.
    static func uptime(bootTime: Observed<Date>, now: Date, formatter: SightFormatter) -> VitalReadout {
        switch bootTime {
        case let .known(boot):
            let seconds = now.timeIntervalSince(boot)
            guard seconds.isFinite, seconds >= 0, seconds < longestUptime else {
                return VitalReadout(shown: .invalid, spoken: VitalsText.invalidSpoken)
            }
            let text = formatter.duration(.seconds(seconds))
            return VitalReadout(shown: .text(text), spoken: text)
        case .unknown(.notReported):
            return VitalReadout(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)
        case .unknown(.notCovered):
            return VitalReadout(shown: .word(VitalsText.unavailableShown), spoken: VitalsText.unavailableSpoken(nil))
        }
    }

    /// The caption of the chart's highest point of a line over a window: "Peak 71% at 9:14 AM" today, "Peak 71%
    /// yesterday at 9:14 AM" on another day. The highest of what the chart draws, the earliest if two are equal.
    /// Leave it out if usage is missing over any part of either drawn line.
    static func peak(
        of line: SystemMetricLine,
        covering lines: (user: SystemMetricLine, system: SystemMetricLine)? = nil,
        in window: DateInterval,
        now: Date,
        formatter: SightFormatter
    ) -> String? {
        let usage = SystemChartGeometry.runs(of: line.drawn, in: window)
        guard let highest = usage.joined().max(by: { $0.value < $1.value }) else { return nil }
        if let lines {
            let user = SystemChartGeometry.runs(of: lines.user.drawn, in: window)
            let system = SystemChartGeometry.runs(of: lines.system.drawn, in: window)
            guard covers(user, with: usage, peak: highest.value), covers(system, with: usage, peak: highest.value),
                  confirms(highest, user: user, system: system)
            else { return nil }
        }
        guard let (shown, _) = VitalReadout.written(highest.value, line.now.unit, formatter, compactRates: false),
              case let .text(value) = shown
        else { return nil }
        guard formatter.calendar.isDate(highest.time, inSameDayAs: now) else {
            return CPUDetailText.peak(
                value,
                onAnotherDay: ChartText.moment(highest.time, now: now, formatter: formatter)
            )
        }
        return CPUDetailText.peak(value, at: formatter.clockTime(highest.time))
    }

    /// CPU samples give all three shares together. The two lines must account for the named total
    /// at that same time, and cannot add up to a higher reading elsewhere.
    private static func confirms(
        _ peak: VitalSeries.Reading,
        user: [[VitalSeries.Reading]],
        system: [[VitalSeries.Reading]]
    ) -> Bool {
        var readings = system.joined().makeIterator()
        var next = readings.next()
        var matched = false
        for part in user.joined() {
            while let other = next, other.time < part.time {
                next = readings.next()
            }
            guard let other = next, other.time == part.time else { continue }
            let difference = part.value + other.value - peak.value
            if difference > VitalUnit.fractionRoundingError {
                return false
            }
            if part.time == peak.time {
                matched = abs(difference) <= VitalUnit.fractionRoundingError
            }
        }
        return matched
    }

    /// Each continuous run needs a single run of total usage spanning it, including both ends.
    private static func covers(
        _ runs: [[VitalSeries.Reading]],
        with usage: [[VitalSeries.Reading]],
        peak: Double
    ) -> Bool {
        var remaining = usage[...]
        for run in runs {
            guard let first = run.first, let last = run.last else { continue }
            remaining = remaining.drop { ($0.last?.time ?? .distantPast) < first.time }
            guard let total = remaining.first, let start = total.first, let end = total.last,
                  start.time <= first.time, end.time >= last.time, run.allSatisfy({ $0.value <= peak })
            else { return false }
        }
        return true
    }
}
