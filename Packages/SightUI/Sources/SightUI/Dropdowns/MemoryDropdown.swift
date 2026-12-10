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
        self.now = now
        self.span = span
    }

    /// The chart's window: the span that ends now.
    public var window: DateInterval {
        span.window(endingAt: now)
    }
}
