// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the CPU detail draws (B17): usage now, user and system time over the range, each core, the load
/// averages, the uptime and the top users.
///
/// The view takes only this and callbacks, never a provider. System's feed (`SystemFeed`, in `SightPresentation`)
/// fills it from the sampler, the metrics store and the per-process sampler; the previews fill it from
/// `CPUDetailSamples`. "Now" is given, never read from a
/// clock, so a preview, a test or demo mode shows exactly one moment.
///
/// The cores are in the kernel's order. They are not grouped into performance and efficiency cores, and the chip is
/// not named: no documented interface says which core is of which kind (docs/engineering/vitals/cpu.md §4, §9;
/// decision #40 d), as in the CPU dropdown (A7a).
///
/// What a chart says under itself ("Recorded since 9:14 AM", the breaks VoiceOver reads) is worked out from each
/// line's `ChartNote` and `now` every time the view draws. The notes are the feed's: it makes them again at least once
/// a minute while the view is shown and publishes this again (the view asks for that with `onRefresh`).
public struct CPUDetail: Sendable, Codable, Hashable {
    /// The most cores the detail draws. More than any Mac has; a list from outside is cut here, at the boundary.
    public static let maximumCores = 128

    /// How many load averages there are: over 1, 5 and 15 minutes.
    public static let loadAverageCount = 3

    /// The moment the detail shows: the chart ends here.
    public let now: Date

    /// How much history the chart shows: the toolbar's range, shared with the overview.
    public let range: ChartRange

    /// Share of all cores' time in use (`cpu.usage`): the big number, and where the peak is read from.
    public let usage: SystemMetricLine

    /// Share of all cores' time in user mode (`cpu.user`): the chart's first line, and the User figure.
    public let user: SystemMetricLine

    /// Share of all cores' time in the kernel (`cpu.system`): the chart's second line, and the System figure.
    public let system: SystemMetricLine

    /// Each core's share of its time in use, in the kernel's order; at most `maximumCores`.
    public let cores: [VitalMetric]

    /// The load averages over 1, 5 and 15 minutes, in that order.
    public let loadAverages: [VitalMetric]

    /// How many cores the Mac has: "of 12 cores".
    public let coreCount: Observed<Int>

    /// When the Mac last started; the uptime is worked out from it and now.
    public let bootTime: Observed<Date>

    /// The top users by share of the whole Mac's CPU, shown from 4×: `nil` with no per-process provider at all,
    /// `.unknown(.notReported)` before its first pass, `.unknown(.notCovered)` where it cannot be read.
    public let topUsers: Observed<SystemTopUsers>?

    /// Whether nothing has been recorded yet: the sentence "Collecting. Charts fill in as the minutes pass." shows
    /// under the chart (F7, empty).
    public let isCollecting: Bool

    /// Makes the detail's content. Cores past `maximumCores` and load averages past the third are left out.
    public init(
        now: Date,
        range: ChartRange,
        usage: SystemMetricLine,
        user: SystemMetricLine,
        system: SystemMetricLine,
        cores: [VitalMetric],
        loadAverages: [VitalMetric],
        coreCount: Observed<Int>,
        bootTime: Observed<Date>,
        topUsers: Observed<SystemTopUsers>?,
        isCollecting: Bool = false
    ) {
        self.now = now
        self.range = range
        self.usage = usage
        self.user = user
        self.system = system
        self.cores = Array(cores.prefix(Self.maximumCores))
        self.loadAverages = Array(loadAverages.prefix(Self.loadAverageCount))
        self.coreCount = coreCount
        self.bootTime = bootTime
        self.topUsers = topUsers
        self.isCollecting = isCollecting
    }

    /// Decodes the content and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            now: container.decode(Date.self, forKey: .now),
            range: container.decode(ChartRange.self, forKey: .range),
            usage: container.decode(SystemMetricLine.self, forKey: .usage),
            user: container.decode(SystemMetricLine.self, forKey: .user),
            system: container.decode(SystemMetricLine.self, forKey: .system),
            cores: container.decode([VitalMetric].self, forKey: .cores),
            loadAverages: container.decode([VitalMetric].self, forKey: .loadAverages),
            coreCount: container.decode(Observed<Int>.self, forKey: .coreCount),
            bootTime: container.decode(Observed<Date>.self, forKey: .bootTime),
            topUsers: container.decodeIfPresent(Observed<SystemTopUsers>.self, forKey: .topUsers),
            isCollecting: container.decodeIfPresent(Bool.self, forKey: .isCollecting) ?? false
        )
    }

    /// The window the chart draws: the range, ending now.
    public var window: DateInterval {
        range.window(endingAt: now)
    }
}
