// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the CPU dropdown draws (A7a): usage now, user and system time over the span, each core, the load
/// averages, the uptime and the top users.
///
/// The cores are in the kernel's order. They are not grouped by kind of core: no documented interface says which
/// core is of which kind (docs/engineering/vitals/cpu.md §4, §9). "Now" is given, never read from a clock here.
public struct CPUDropdown: Sendable, Codable, Hashable {
    /// Share of all cores' time in use: the header's value.
    public let usage: VitalMetric
    /// Share of all cores' time in user mode: the chart's first line and the breakdown.
    public let user: VitalMetric
    /// Share of all cores' time in the kernel: the chart's second line and the breakdown.
    public let system: VitalMetric
    /// Each core's share of its time in use, in the kernel's order.
    public let cores: [VitalMetric]
    /// The load averages over 1, 5 and 15 minutes, in that order.
    public let loadAverages: [VitalMetric]
    /// How many cores the Mac has: the header's second line.
    public let coreCount: Observed<Int>
    /// When the Mac last started; the uptime is worked out from it and now.
    public let bootTime: Observed<Date>
    /// The top users by share of the whole Mac's CPU, or why there are none.
    public let topUsers: Observed<ProcessList>
    /// When the per-process pass the top users come from was taken, or `nil` when it is not known. A row's bar is
    /// its figure's share of the Mac's CPU in use at that moment, or at `now` without one.
    public let topUsersTime: Date?
    /// The moment the dropdown shows.
    public let now: Date
    /// How much history the chart shows.
    public let span: DropdownSpan

    /// Makes the dropdown's content.
    public init(
        usage: VitalMetric,
        user: VitalMetric,
        system: VitalMetric,
        cores: [VitalMetric],
        loadAverages: [VitalMetric],
        coreCount: Observed<Int>,
        bootTime: Observed<Date>,
        topUsers: Observed<ProcessList>,
        topUsersTime: Date? = nil,
        now: Date,
        span: DropdownSpan = .lastHour
    ) {
        self.usage = usage
        self.user = user
        self.system = system
        self.cores = cores
        self.loadAverages = loadAverages
        self.coreCount = coreCount
        self.bootTime = bootTime
        self.topUsers = topUsers
        self.topUsersTime = topUsersTime
        self.now = now
        self.span = span
    }

    /// The chart's window: the span that ends now.
    public var window: DateInterval {
        span.window(endingAt: now)
    }

    /// The Mac's CPU in use that a top user's bar is a share of: at the moment of the pass the list comes from, so
    /// the bars change with the list and not every second; at now when that moment is not known.
    var topUsersWhole: Double? {
        usage.currentValue(at: topUsersTime ?? now)
    }

    /// The header's second line, the core count: "12 cores". A Mac has at least one core, so a count below one
    /// cannot be right and is treated as no reading: no second line, never "0 cores".
    func detail(_ formatter: SightFormatter) -> DropdownDetail? {
        guard case let .known(count) = coreCount, count > 0 else { return nil }
        return DropdownDetail(DropdownText.coreCount(formatter.count(count), isOne: count == 1))
    }
}
