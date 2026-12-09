// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One reading of a metric at one time, as a view receives it.
///
/// The same shape as the sampler's point, so the app maps one into the other directly. An unknown reading is a
/// point too: it says a read happened and gave nothing, so a line never joins across it.
public struct VitalPoint: Sendable, Codable, Hashable {
    /// When the read began, on the Mac's clock.
    public let time: Date

    /// The reading, or why there is none.
    public let reading: Observed<Double>

    /// Makes a point.
    public init(time: Date, reading: Observed<Double>) {
        self.time = time
        self.reading = reading
    }
}

/// A metric's readings over a stretch of time, with the gaps in which nothing was read.
///
/// The gaps follow `architecture.md` §6.3: a gap runs from the first slot without a reading, and the first point
/// at or after its start ends it there, whatever end it was published with. So a line breaks between two points
/// when a gap starts strictly between them, and never because of a gap that a point has already ended.
public struct VitalSeries: Sendable, Hashable {
    /// A known reading: a time and a value.
    public struct Reading: Sendable, Hashable {
        /// When the read began.
        public let time: Date

        /// The value, in the metric's unit.
        public let value: Double
    }

    /// The points, oldest first. They may start before the window a view shows, so that a metric read rarely
    /// still has a line from the window's left edge.
    public let points: [VitalPoint]

    /// The stretches in which the source could not read, oldest first.
    public let gaps: [ObservationGap]

    /// Makes a series. Points and gaps are put in time order; points with the same time keep the order given.
    public init(points: [VitalPoint], gaps: [ObservationGap] = []) {
        self.points = points.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
        self.gaps = gaps.sorted { $0.from < $1.from }
    }

    /// A series with no points and no gaps.
    public static let empty = VitalSeries(points: [])

    /// The newest point, known or not.
    public var newest: VitalPoint? {
        points.last
    }

    /// The newest gap that started after the newest point, if any: the series is inside it now, because no point
    /// has ended it. With no points at all, the newest gap.
    public var openGap: ObservationGap? {
        guard let newest else { return gaps.last }
        return gaps.last { $0.from > newest.time }
    }

    /// The stretches a line may join: runs of known, valid readings with no unknown point and no gap start
    /// between neighbors. A reading that cannot be right in the unit (`VitalUnit.value(of:)`: negative, not finite,
    /// or a share above 100 percent) breaks the line as an unknown one does; it is never drawn as zero or clamped.
    public func runs(as unit: VitalUnit) -> [[Reading]] {
        var runs: [[Reading]] = []
        var current: [Reading] = []
        var previousTime: Date?
        var gapIndex = 0
        for point in points {
            // Skip the gaps that start at or before the previous point: a point ended them.
            if let previousTime {
                while gapIndex < gaps.count, gaps[gapIndex].from <= previousTime {
                    gapIndex += 1
                }
                if gapIndex < gaps.count, gaps[gapIndex].from < point.time, !current.isEmpty {
                    runs.append(current)
                    current = []
                }
            }
            previousTime = point.time
            guard case let .known(reading) = point.reading, let value = unit.value(of: reading) else {
                if !current.isEmpty {
                    runs.append(current)
                    current = []
                }
                continue
            }
            current.append(Reading(time: point.time, value: value))
        }
        if !current.isEmpty {
            runs.append(current)
        }
        return runs
    }

    /// The known, valid readings whose time falls inside an interval, ends included.
    func readings(in interval: DateInterval, as unit: VitalUnit) -> [Reading] {
        runs(as: unit).joined().filter { interval.contains($0.time) }
    }
}

extension VitalSeries: Codable {
    private enum CodingKeys: String, CodingKey {
        case points
        case gaps
    }

    /// Decodes a series and puts its points and gaps in time order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            points: container.decode([VitalPoint].self, forKey: .points),
            gaps: container.decode([ObservationGap].self, forKey: .gaps)
        )
    }

    /// Encodes the points and gaps.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(points, forKey: .points)
        try container.encode(gaps, forKey: .gaps)
    }
}
