// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the memory dropdown draws (A7b): the share in use now, app, wired and compressed memory over the span,
/// the pressure, swap and the top users.
///
/// Used is the figure Activity Monitor shows, not the sum of app, wired and compressed memory, and the two can
/// differ either way (decision #32): the view never draws the parts as adding up to used.
public struct MemoryDropdown: Sendable, Codable, Hashable {
    /// The share of installed memory in use: the header's value.
    public let usedShare: VitalMetric
    /// Memory in use, in bytes: the header's second line.
    public let used: VitalMetric
    /// App memory, in bytes: the chart's first line and the first part of the bar.
    public let app: VitalMetric
    /// Wired memory, in bytes: the second.
    public let wired: VitalMetric
    /// Compressed memory, in bytes: the third.
    public let compressed: VitalMetric
    /// Swap in use, in bytes.
    public let swapUsed: VitalMetric
    /// Swap set up now, in bytes; a known zero means none is set up.
    public let swapTotal: VitalMetric
    /// The pressure level, or why there is none yet.
    public let pressure: MemoryPressureState
    /// The Mac's installed memory, in bytes.
    public let installed: Observed<Int64>
    /// The top users by memory footprint, or why there are none.
    public let topUsers: Observed<ProcessList>
    /// When the per-process pass the top users come from was taken, or `nil` when it is not known. A row's bar is
    /// its figure's share of the memory in use at that moment, or at `now` without one.
    public let topUsersTime: Date?
    /// The moment the dropdown shows.
    public let now: Date
    /// How much history the chart shows.
    public let span: DropdownSpan

    /// Makes the dropdown's content.
    public init(
        usedShare: VitalMetric,
        used: VitalMetric,
        app: VitalMetric,
        wired: VitalMetric,
        compressed: VitalMetric,
        swapUsed: VitalMetric,
        swapTotal: VitalMetric,
        pressure: MemoryPressureState,
        installed: Observed<Int64>,
        topUsers: Observed<ProcessList>,
        topUsersTime: Date? = nil,
        now: Date,
        span: DropdownSpan = .lastHour
    ) {
        self.usedShare = usedShare
        self.used = used
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.pressure = pressure
        self.installed = installed
        self.topUsers = topUsers
        self.topUsersTime = topUsersTime
        self.now = now
        self.span = span
    }

    /// The chart's window: the span that ends now.
    public var window: DateInterval {
        span.window(endingAt: now)
    }

    /// The memory in use that a top user's bar is a share of: at the moment of the pass the list comes from, so the
    /// bars change with the list and not every second; at now when that moment is not known.
    var topUsersWhole: Double? {
        used.currentValue(at: topUsersTime ?? now)
    }

    /// The header's second line: "15 GB used of 24 GB", read "15 gigabytes used of 24 gigabytes"; `nil` while
    /// either is unknown. Installed memory is written whole (decision #32). Memory used above installed memory cannot
    /// be right, so the used figure takes the dash ("— used of 24 GB") and is read as no valid reading.
    func detail(_ formatter: SightFormatter) -> DropdownDetail? {
        guard let used = used.currentValue(at: now),
              case let .known(installed) = installed,
              let whole = formatter.installedMemoryQuantity(installed)
        else { return nil }
        guard used <= Double(installed),
              let bytes = Int64(exactly: used.rounded()),
              let part = formatter.memorySizeQuantity(bytes)
        else {
            return DropdownDetail(
                shown: DropdownText.usedOf(SightFormatter.placeholder, whole.text),
                spoken: DropdownText.usedOf(VitalsText.invalidSpoken, whole.spokenText)
            )
        }
        return DropdownDetail(
            shown: DropdownText.usedOf(part.text, whole.text),
            spoken: DropdownText.usedOf(part.spokenText, whole.spokenText)
        )
    }

    /// App, wired and compressed memory now, each as a share of installed memory, for the bar of installed memory;
    /// `nil` when any of them or the installed size is unknown, or when the three add up to more than is installed,
    /// so the bar is not drawn rather than drawn wrong.
    func barShares() -> [Double]? {
        let parts = [app, wired, compressed].compactMap { $0.currentValue(at: now) }
        guard parts.count == 3, case let .known(bytes) = installed, bytes > 0 else { return nil }
        let whole = Double(bytes)
        // A hair of tolerance, so parts that fill memory exactly are not lost to rounding.
        guard parts.reduce(0, +) <= whole * (1 + 1e-9) else { return nil }
        return parts.map { $0 / whole }
    }
}
