// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Everything the vitals regions of Glance draw (A3, A5): the status, the meter and the strip.
///
/// The app fills it from the sampler (M1-10); demo mode fills it from the copy guide's sample data. "Now" is given,
/// never read from a clock here, so a preview or a test shows exactly one moment.
public struct GlanceVitalsModel: Sendable, Hashable {
    /// How much history a sparkline in the strip shows: the last minute (A3).
    public static let sparklineSpan: TimeInterval = 60

    /// The most tiles the strip has room for.
    public static let maximumTiles = 4

    /// The status sentence and its second line.
    public let status: GlanceStatus

    /// The meter in the header.
    public let meter: MeterPicture

    /// The tiles, left to right. The app picks them: CPU, memory, network, and battery, or disk on a Mac without a
    /// battery. A vital this Mac cannot report has no tile. Only the first four are drawn.
    public let tiles: [GlanceVitalsTile]

    /// The moment the strip shows: its sparklines end here.
    public let now: Date

    /// Makes a model.
    public init(status: GlanceStatus, meter: MeterPicture, tiles: [GlanceVitalsTile], now: Date) {
        self.status = status
        self.meter = meter
        self.tiles = Array(tiles.prefix(Self.maximumTiles))
        self.now = now
    }

    /// The window a sparkline covers: the minute before now.
    public var window: DateInterval {
        DateInterval(start: now.addingTimeInterval(-Self.sparklineSpan), end: now)
    }
}
