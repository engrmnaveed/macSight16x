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

/// A metric's readings over a stretch of time, with the gaps in which nothing was read, and how often its source is
/// read.
///
/// The gaps follow `architecture.md` §6.3: a gap runs from the first slot without a reading, and the first point
/// at or after its start ends it there, whatever end it was published with. So a line breaks between two points
/// when a gap starts strictly between them, and never because of a gap that a point has already ended.
///
/// "Now" is given, never read from a clock. A point dated after now (the Mac's clock was set back) is ignored: it is
/// neither drawn nor taken as the current reading.
public struct VitalSeries: Sendable, Hashable {
    /// A known reading: a time and a value.
    public struct Reading: Sendable, Hashable {
        /// When the read began.
        public let time: Date

        /// The value, in the metric's unit.
        public let value: Double
    }

    /// How much older than one read interval the newest reading may be and still be held to now, in seconds. A
    /// point is dated when its read began and arrives when the read ends, and the sampler wakes on a one-second grid:
    /// one second for the wakeup, one for the read.
    public static let holdSlack: TimeInterval = 2

    /// The points, oldest first. They may start before the window a view shows, so that a metric read rarely
    /// still has a line from the window's left edge.
    public let points: [VitalPoint]

    /// The stretches in which the source could not read, oldest first.
    public let gaps: [ObservationGap]

    /// How often the source is read now, in seconds, as the sampler's rule for it says; `nil` when the series has
    /// no regular interval. It sets how long the newest value is held (`lines(in:as:)`).
    public let readInterval: TimeInterval?

    /// The slowest interval between raw readings, in seconds. A series already worked out from history buckets
    /// carries its breaks in the points themselves and has no such interval.
    private let slowestInterval: TimeInterval?

    /// Makes a series. Points and gaps are put in time order; points with the same time keep the order given. An
    /// interval that is not positive and finite is no interval.
    public init(
        readInterval: TimeInterval?,
        slowestInterval: TimeInterval? = nil,
        points: [VitalPoint],
        gaps: [ObservationGap] = []
    ) {
        self.readInterval = readInterval.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.slowestInterval = slowestInterval.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.points = points.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
        self.gaps = gaps.sorted { $0.from < $1.from }
    }

    /// A series with no points, no gaps and no interval.
    public static let empty = VitalSeries(readInterval: nil, points: [])

    /// The newest point at or before now, known or not.
    public func current(at now: Date) -> VitalPoint? {
        points.last { $0.time <= now }
    }

    /// Whether a point is recent enough to stand for now: no older than one read interval plus `holdSlack`, the same
    /// limit as the hold. A series without an interval has no limit to judge by, and its point stands.
    public func isRecent(_ point: VitalPoint, at now: Date) -> Bool {
        guard let readInterval else { return true }
        return now.timeIntervalSince(point.time) <= readInterval + Self.holdSlack
    }

    /// The newest gap that started after the current point and by now, if any: the series is inside it now, because
    /// no point has ended it. With no current point, the newest gap that started by now.
    public func openGap(at now: Date) -> ObservationGap? {
        let started = gaps.filter { $0.from <= now }
        guard let current = current(at: now) else { return started.last }
        return started.last { $0.from > current.time }
    }

    /// The stretches a line may join: runs of known, valid readings with no unknown point, gap start or stretch
    /// of silence between neighbors. A reading that cannot be right in the unit (`VitalUnit.value(of:)`: not finite,
    /// or a share above 100 percent) breaks the line as an unknown one does; it is never drawn as zero or clamped.
    public func runs(as unit: VitalUnit) -> [[Reading]] {
        var runs: [[Reading]] = []
        var current: [Reading] = []
        var previousTime: Date?
        var gapIndex = 0
        let silence = slowestInterval.map { 2 * $0 } ?? .infinity
        for point in points {
            // Skip the gaps that start at or before the previous point: a point ended them.
            if let previousTime {
                while gapIndex < gaps.count, gaps[gapIndex].from <= previousTime {
                    gapIndex += 1
                }
                let gap = gapIndex < gaps.count && gaps[gapIndex].from < point.time
                if !current.isEmpty, gap || point.time.timeIntervalSince(previousTime) >= silence {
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

    /// The lines a sparkline draws in a window that ends now, oldest first, each a run cut to the window.
    ///
    /// - Points after now are ignored.
    /// - With no real reading inside the window there is no line at all, whatever came before it: a value held from
    ///   outside the window would draw a flat line, and a trend, that no reading supports.
    /// - A run that crosses the window's left edge starts there, at the value it passes through.
    /// - The newest value is held flat to now while its reading is no older than one read interval plus
    ///   `holdSlack`, so a source read every 30 seconds does not stop partway. Never across a gap, an unknown reading
    ///   or a value that cannot be right, and never without an interval.
    public func lines(in window: DateInterval, as unit: VitalUnit) -> [[Reading]] {
        let now = window.end
        var runs = runs(as: unit).map { run in run.filter { $0.time <= now } }.filter { !$0.isEmpty }
        guard runs.joined().contains(where: { $0.time >= window.start }) else { return [] }
        if let held = held(at: now, as: unit), !runs.isEmpty {
            runs[runs.count - 1].append(held)
        }
        return runs.compactMap { run in
            let kept = Self.clip(run, from: window.start)
            return kept.isEmpty ? nil : kept
        }
    }

    /// The newest value at now, when it is held: a valid reading, the current point, recent (`isRecent(_:at:)`),
    /// with no gap started since, in a series with an interval. Its run is the last one, and it ends at this point.
    func held(at now: Date, as unit: VitalUnit) -> Reading? {
        guard readInterval != nil,
              let current = current(at: now), current.time < now, isRecent(current, at: now),
              openGap(at: now) == nil,
              case let .known(reading) = current.reading, let value = unit.value(of: reading)
        else { return nil }
        return Reading(time: now, value: value)
    }

    /// The part of a run from a start, with a reading added where a segment crosses it.
    static func clip(_ run: [Reading], from start: Date) -> [Reading] {
        guard let first = run.firstIndex(where: { $0.time >= start }) else { return [] }
        var kept = Array(run[first...])
        if first > 0, run[first].time > start {
            kept.insert(interpolate(run[first - 1], run[first], at: start), at: 0)
        }
        return kept
    }

    /// The reading a straight line between two readings passes through at a time between them.
    private static func interpolate(_ earlier: Reading, _ later: Reading, at time: Date) -> Reading {
        let span = later.time.timeIntervalSince(earlier.time)
        let share = span > 0 ? time.timeIntervalSince(earlier.time) / span : 0
        return Reading(time: time, value: earlier.value + (later.value - earlier.value) * share)
    }
}

extension VitalSeries: Codable {
    private enum CodingKeys: String, CodingKey {
        case readInterval
        case slowestInterval
        case points
        case gaps
    }

    /// Decodes a series and keeps the initializer's rules: points and gaps in time order, only a positive, finite
    /// interval.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            readInterval: container.decodeIfPresent(TimeInterval.self, forKey: .readInterval),
            slowestInterval: container.decodeIfPresent(TimeInterval.self, forKey: .slowestInterval),
            points: container.decode([VitalPoint].self, forKey: .points),
            gaps: container.decode([ObservationGap].self, forKey: .gaps)
        )
    }

    /// Encodes the interval, if any, the points and the gaps.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(readInterval, forKey: .readInterval)
        try container.encodeIfPresent(slowestInterval, forKey: .slowestInterval)
        try container.encode(points, forKey: .points)
        try container.encode(gaps, forKey: .gaps)
    }
}
