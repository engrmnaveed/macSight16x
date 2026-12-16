// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the battery dropdown draws (A7e): the charge now and over the last hour, the state in words with its
/// time where one is valid, the battery's maximum capacity and condition where it publishes them, and the top users
/// by power.
///
/// Left out by ruling, so nothing here holds them: cycles, power draw and voltage (they wait for the sensor sources,
/// M1-07), Bluetooth devices (decision #31) and "Unplugged 08:40". The initializer keeps rules that decoding keeps
/// too: the time is the one that belongs to the state, a share is always a share, and a row the battery does not
/// publish is not held at all. "Now" is given, never read from a clock here.
public struct BatteryDropdown: Sendable, Codable, Hashable {
    /// The battery's state as the dropdown shows it: one of the system's four, or the state that stands in its place.
    ///
    /// The four follow `battery.state` (docs/engineering/vitals/battery.md §3). A state the system did not give is
    /// `noReading`, as a reading of "not reported" is everywhere else.
    public enum State: Sendable, Codable, Hashable {
        /// Nothing has been read since the app started.
        case notReadYet
        /// The battery cannot be read, and why if the source says.
        case unavailable(VitalUnavailableReason?)
        /// The last read gave no state, or the reading is late.
        case noReading
        /// The Mac runs on its battery.
        case onBattery
        /// On a power adapter, and the battery takes charge.
        case charging
        /// On a power adapter with the battery full.
        case full
        /// On a power adapter, and the battery does not take charge.
        case notCharging

        /// Which time belongs to the state, or `nil` where none is valid (battery.md §3: the time to empty is valid
        /// only on battery, the time to full only while charging).
        var timeKind: TimeKind? {
            switch self {
            case .onBattery: .left
            case .charging: .untilFull
            case .notReadYet, .unavailable, .noReading, .full, .notCharging: nil
            }
        }

        /// Whether the battery cannot be read.
        var isUnavailable: Bool {
            if case .unavailable = self {
                true
            } else {
                false
            }
        }

        /// The state's word in the header's second line, or `nil` where the state has none to say: before the first
        /// read, and where the battery cannot be read, the header's value says so and nothing is added.
        var word: String? {
            switch self {
            case .onBattery: BatteryDropdownText.onBattery
            case .charging: BatteryDropdownText.charging
            case .full: BatteryDropdownText.full
            case .notCharging: BatteryDropdownText.notCharging
            case .noReading: BatteryDropdownText.notReported
            case .notReadYet, .unavailable: nil
            }
        }
    }

    /// Which time a state has.
    enum TimeKind: Hashable {
        /// The time until the battery is empty, while on battery.
        case left
        /// The time until the battery is full, while charging.
        case untilFull

        /// The row's label.
        var label: String {
            switch self {
            case .left: BatteryDropdownText.timeLeftLabel
            case .untilFull: BatteryDropdownText.untilFullLabel
            }
        }

        /// The time as the header's second line puts it: "5 h 12 min left", "42 min until full".
        func phrase(_ duration: String) -> String {
            switch self {
            case .left: BatteryDropdownText.timeLeft(duration)
            case .untilFull: BatteryDropdownText.untilFull(duration)
            }
        }
    }

    /// The battery's condition as the system reports it (`BatteryHealth`, battery.md §1), or the state in its place.
    public enum Condition: Sendable, Codable, Hashable {
        /// The battery publishes a condition and none has been read yet.
        case notReadYet
        /// The last read gave no condition.
        case noReading
        /// The system's "good".
        case good
        /// The system's "fair".
        case fair
        /// The system's "poor".
        case poor
        /// The system's "check battery".
        case checkBattery
        /// The system's "permanent battery failure".
        case permanentFailure
    }

    /// What a row of the breakdown is.
    enum RowKind: Hashable {
        case time
        case maximumCapacity
        case condition
    }

    /// One row of the breakdown under the chart: its label and what stands beside it.
    struct Row: Hashable {
        let kind: RowKind
        let label: String
        let readout: VitalReadout
    }

    /// The charge, a share of the full charge: the header's value and the chart's line. Always read as a share, on a
    /// scale of 0 to 100 percent whatever the data.
    public let charge: VitalMetric
    /// The state, in words in the header's second line.
    public let state: State
    /// The time that goes with the state, in seconds: the time to empty on battery, the time to full while charging.
    /// `nil` in every other state. While the system is still estimating it is unknown, never zero.
    public let time: Observed<TimeInterval>?
    /// How much the battery can hold now as a share of what it held new, or `nil` where the battery does not publish
    /// it: that row is then not drawn. Kept only for a metric whose source can read it, and never for a battery that
    /// cannot be read.
    public let maximumCapacity: VitalMetric?
    /// The condition, or `nil` where the battery does not publish one: that row is then not drawn. Always `nil` for a
    /// battery that cannot be read, and not read yet for one that has not been read.
    public let condition: Condition?
    /// The top users by power, in watts, or why there are none.
    public let topUsers: Observed<ProcessList>
    /// The moment the dropdown shows.
    public let now: Date
    /// How much history the chart shows.
    public let span: DropdownSpan

    /// Makes the dropdown's content.
    ///
    /// The time that goes with the state is picked here, so a caller may hold both: a time in any state it does not
    /// belong to is not kept.
    ///
    /// - Parameters:
    ///   - charge: `battery.charge`.
    ///   - state: `battery.state`.
    ///   - timeToEmpty: `battery.time.empty`, unknown while the system is still estimating.
    ///   - timeToFull: `battery.time.full`, unknown while the system is still estimating.
    ///   - maximumCapacity: `battery.capacity.maximum`, or `nil` where the battery does not publish it.
    ///   - condition: `battery.health`, or `nil` where the battery does not publish it.
    ///   - topUsers: The apps that draw the most power.
    ///   - now: The moment the dropdown shows.
    ///   - span: How much history the chart shows.
    public init(
        charge: VitalMetric,
        state: State,
        timeToEmpty: Observed<TimeInterval> = .unknown(.notReported),
        timeToFull: Observed<TimeInterval> = .unknown(.notReported),
        maximumCapacity: VitalMetric? = nil,
        condition: Condition? = nil,
        topUsers: Observed<ProcessList>,
        now: Date,
        span: DropdownSpan = .lastHour
    ) {
        self.init(
            charge: charge,
            state: state,
            time: state.timeKind.map { $0 == .left ? timeToEmpty : timeToFull },
            maximumCapacity: maximumCapacity,
            condition: condition,
            topUsers: topUsers,
            now: now,
            span: span
        )
    }

    /// What the public initializer and decoding both end in, so the rules are the same: a time only in a state that
    /// has one (and unknown, not absent, when a state that has one was given none), a charge and a maximum capacity
    /// as shares, and a maximum capacity only from a source that can read it. The rows follow the state: a battery
    /// that cannot be read has no maximum capacity and no condition to show beside "Unavailable", and one not read yet
    /// has a condition not read yet, whatever was handed in.
    private init(
        charge: VitalMetric,
        state: State,
        time: Observed<TimeInterval>?,
        maximumCapacity: VitalMetric?,
        condition: Condition?,
        topUsers: Observed<ProcessList>,
        now: Date,
        span: DropdownSpan
    ) {
        self.charge = Self.share(charge)
        self.state = state
        self.time = state.timeKind == nil ? nil : time ?? .unknown(.notReported)
        self.maximumCapacity = state.isUnavailable ? nil : maximumCapacity
            .flatMap { $0.availability == .available ? Self.share($0) : nil }
        self.condition = switch state {
        case .unavailable: nil
        case .notReadYet: condition.map { _ in .notReadYet }
        case .noReading, .onBattery, .charging, .full, .notCharging: condition
        }
        self.topUsers = topUsers
        self.now = now
        self.span = span
    }

    /// Decodes the dropdown and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            charge: container.decode(VitalMetric.self, forKey: .charge),
            state: container.decode(State.self, forKey: .state),
            time: container.decodeIfPresent(Observed<TimeInterval>.self, forKey: .time),
            maximumCapacity: container.decodeIfPresent(VitalMetric.self, forKey: .maximumCapacity),
            condition: container.decodeIfPresent(Condition.self, forKey: .condition),
            topUsers: container.decode(Observed<ProcessList>.self, forKey: .topUsers),
            now: container.decode(Date.self, forKey: .now),
            span: container.decode(DropdownSpan.self, forKey: .span)
        )
    }

    /// The same readings, read as a share whatever unit they came in: a figure that is not between 0 and 100 percent
    /// then cannot be right (`VitalUnit.value(of:)`), where it would have gone on another scale.
    private static func share(_ metric: VitalMetric) -> VitalMetric {
        VitalMetric(unit: .fraction, availability: metric.availability, series: metric.series)
    }

    /// The chart's window: the span that ends now.
    public var window: DateInterval {
        span.window(endingAt: now)
    }

    // MARK: What is drawn

    /// The header's value: the charge now, or what stands in its place. A charge that cannot be right is "—".
    func chargeReadout(_ formatter: SightFormatter) -> VitalReadout {
        VitalReadout(metric: charge, window: window, scale: .fraction, formatter: formatter)
    }

    /// The header's second line: the state's word, then the time where one is valid, "On battery · 5 h 12 min left",
    /// "Charging · 42 min until full", read with a comma. Without a valid time (still being estimated, or one that
    /// cannot be right) the state's word stands alone, and its row says why. `nil` where the state has no word.
    func detail(_ formatter: SightFormatter) -> DropdownDetail? {
        guard let word = state.word else { return nil }
        guard let kind = state.timeKind, case let .known(seconds)? = time,
              let duration = Self.duration(seconds, formatter)
        else { return DropdownDetail(word) }
        let phrase = kind.phrase(duration)
        return DropdownDetail(
            shown: BatteryDropdownText.stateWithTime(word, phrase),
            spoken: VitalsText.listing([word, phrase])
        )
    }

    /// The rows under the chart, in a fixed order: the time the state has, then the maximum capacity and the condition
    /// where the battery publishes them.
    func rows(_ formatter: SightFormatter) -> [Row] {
        var rows: [Row] = []
        if let kind = state.timeKind, let time {
            rows.append(Row(kind: .time, label: kind.label, readout: Self.timeReadout(time, formatter)))
        }
        if let maximumCapacity {
            rows.append(Row(
                kind: .maximumCapacity,
                label: BatteryDropdownText.maximumCapacity,
                readout: VitalReadout(metric: maximumCapacity, window: window, scale: .fraction, formatter: formatter)
            ))
        }
        if let condition {
            rows.append(Row(
                kind: .condition,
                label: BatteryDropdownText.condition,
                readout: Self.readout(condition)
            ))
        }
        return rows
    }

    // MARK: Words for a time and a condition

    /// The longest time a battery has to empty or to fill that can be right: a year. Past it, the figure is a fault.
    static let longestTime: TimeInterval = 365 * 86400

    /// A time as written ("5 h 12 min"), or `nil` when it cannot be right: not a number, below a second (zero is what
    /// the system's dictionary says where a time does not apply, and under a second it would read "0 seconds") or past
    /// `longestTime`.
    static func duration(_ seconds: TimeInterval, _ formatter: SightFormatter) -> String? {
        guard seconds.isFinite, seconds >= 1, seconds < longestTime else { return nil }
        return formatter.duration(.seconds(seconds))
    }

    /// A time as drawn and read, or what stands in its place: "No reading" while the system is still estimating,
    /// "Unavailable" where it cannot give one, "—" for a figure that cannot be right. Never a zero.
    static func timeReadout(_ time: Observed<TimeInterval>, _ formatter: SightFormatter) -> VitalReadout {
        switch time {
        case let .known(seconds):
            guard let written = duration(seconds, formatter) else {
                return VitalReadout(shown: .invalid, spoken: VitalsText.invalidSpoken)
            }
            return VitalReadout(shown: .text(written), spoken: written)
        case .unknown(.notReported):
            return VitalReadout(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken)
        case .unknown(.notCovered):
            return VitalReadout(shown: .word(VitalsText.unavailableShown), spoken: VitalsText.unavailableSpoken(nil))
        }
    }

    /// A condition as drawn and read: its word, or the state in its place.
    static func readout(_ condition: Condition) -> VitalReadout {
        let word = { (text: String) in VitalReadout(shown: .text(text), spoken: text) }
        switch condition {
        case .notReadYet:
            return VitalReadout(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)
        case .noReading:
            return VitalReadout(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken)
        case .good: return word(BatteryDropdownText.good)
        case .fair: return word(BatteryDropdownText.fair)
        case .poor: return word(BatteryDropdownText.poor)
        case .checkBattery: return word(BatteryDropdownText.checkBattery)
        case .permanentFailure: return word(BatteryDropdownText.permanentFailure)
        }
    }
}
