// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A span of time laid over the width of a lane (B7; views.md §14.6).
struct SessionTimeScale: Equatable {
    /// A part of the lane, from its leading edge.
    struct Part: Equatable {
        let start: CGFloat
        let width: CGFloat
    }

    let span: ClosedRange<Date>
    let width: CGFloat

    /// How long the span is, in seconds.
    var duration: TimeInterval {
        span.upperBound.timeIntervalSince(span.lowerBound)
    }

    /// Where a time falls, from the leading edge. A time outside the span is at its nearer end, so that something which
    /// happened as the page was made is still drawn. A span with no length puts everything at its end.
    func place(of time: Date) -> CGFloat {
        guard duration > 0 else { return width }
        let share = time.timeIntervalSince(span.lowerBound) / duration
        guard share.isFinite else { return width }
        return width * CGFloat(min(1, max(0, share)))
    }

    /// The part of a stretch of time that is inside the span, or `nil` where none is.
    func part(from start: Date, to end: Date) -> Part? {
        guard duration > 0, start <= end, end > span.lowerBound, start < span.upperBound else { return nil }
        let left = place(of: start)
        return Part(start: left, width: place(of: end) - left)
    }

    /// The nearest half point, a whole pixel on a Retina display, so that thin lines are crisp.
    static func pixel(_ value: CGFloat) -> CGFloat {
        (value * 2).rounded() / 2
    }
}

/// Things at places along a lane that are too close to be drawn apart, as one.
struct SessionCluster: Equatable {
    /// Its members' places in what it was made from, by time.
    let members: [Int]
    /// Where its first member is.
    let place: CGFloat
    /// Whether its words stand before it rather than after.
    let isFlipped: Bool
    /// The stretch of the lane it needs.
    let extent: ClosedRange<CGFloat>

    /// Puts things that are closer than `room` together, in order along the lane. One that has no room before the
    /// lane's end has its words before it, and is put only with others like it.
    ///
    /// - Parameters:
    ///   - places: Where each thing is, in any order.
    ///   - room: How much of the lane one needs with its words.
    ///   - lead: How much of that is before its place: half its glyph.
    ///   - width: The lane's width.
    static func clusters(_ places: [CGFloat], room: CGFloat, lead: CGFloat, width: CGFloat) -> [SessionCluster] {
        var clusters: [SessionCluster] = []
        for index in places.indices.sorted(by: { (places[$0], $0) < (places[$1], $1) }) {
            let place = places[index]
            let isFlipped = place - lead + room > width && place + lead - room >= 0
            if let last = clusters.last, last.isFlipped == isFlipped, place - last.place < room {
                clusters[clusters.count - 1] = SessionCluster(
                    members: last.members + [index], place: last.place, isFlipped: isFlipped, extent: last.extent
                )
            } else {
                let start = isFlipped ? place + lead - room : place - lead
                let extent = start ... (start + room)
                clusters.append(
                    SessionCluster(members: [index], place: place, isFlipped: isFlipped, extent: extent)
                )
            }
        }
        return clusters
    }

    /// The row each cluster takes: the first where it runs into none before it.
    static func rows(_ clusters: [SessionCluster]) -> [Int] {
        var taken: [[ClosedRange<CGFloat>]] = []
        return clusters.map { cluster in
            let extent = cluster.extent
            let free = taken.firstIndex { row in
                row.allSatisfy { $0.upperBound <= extent.lowerBound || $0.lowerBound >= extent.upperBound }
            }
            if let free {
                taken[free].append(extent)
                return free
            }
            taken.append([extent])
            return taken.count - 1
        }
    }
}

/// The times of a timeline's axis: every ten minutes where they fit, and further apart where they do not (B7).
enum SessionAxis {
    /// A time on the axis.
    struct Tick: Equatable {
        /// The middle of its label.
        let middle: CGFloat
        let time: Date
        /// Whether a day starts here, which the label says by the day and not as "12:00 AM".
        let startsDay: Bool
        /// The width its label is given, centred on its place.
        var room = SessionLayout.tickRoom

        /// Where the width its label is given starts.
        var leading: CGFloat {
            middle - room / 2
        }
    }

    /// The steps under a day, in minutes. Each divides a day, so that the times are round ones.
    static let steps = [10, 20, 30, 60, 120, 180, 240, 360, 720]

    private static let minute: TimeInterval = 60
    private static let day: TimeInterval = 86400

    /// The times between the span's ends whose labels run into neither each other nor the ends'.
    ///
    /// - Parameter today: The day the labels are told from. A day of another year is written with its year, so a span
    ///   that starts in one gives every label the room of such a day.
    static func ticks(scale: SessionTimeScale, calendar: Calendar, today: Date) -> [Tick] {
        guard scale.duration > 0, scale.width > 0, scale.duration.isFinite else { return [] }
        let isOneYear = calendar.isDate(scale.span.lowerBound, equalTo: today, toGranularity: .year)
        let room = isOneYear ? SessionLayout.tickRoom : SessionLayout.yearRoom
        let least = Double(room / scale.width) * scale.duration
        let times = steps.first { Double($0) * minute >= least }
            .map { minutesApart($0, in: scale.span, calendar: calendar) }
            ?? daysApart(least / day, in: scale.span, calendar: calendar)
        return times.compactMap { time in
            let tick = Tick(
                middle: scale.place(of: time), time: time, startsDay: calendar.startOfDay(for: time) == time, room: room
            )
            let isClear = tick.leading >= SessionLayout.startRoom
                && tick.leading + room <= scale.width - SessionLayout.endRoom
            return isClear ? tick : nil
        }
    }

    /// Every so many minutes from the start of each day in the span.
    private static func minutesApart(_ minutes: Int, in span: ClosedRange<Date>, calendar: Calendar) -> [Date] {
        var times: [Date] = []
        var day = calendar.startOfDay(for: span.lowerBound)
        while day <= span.upperBound, let next = calendar.date(byAdding: .day, value: 1, to: day), next > day {
            var time = day
            while time < next {
                if span.contains(time) {
                    times.append(time)
                }
                time += Double(minutes) * minute
            }
            day = next
        }
        return times
    }

    /// The starts of days, one, two, four or more days apart: the first step that is at least `least` days.
    private static func daysApart(_ least: Double, in span: ClosedRange<Date>, calendar: Calendar) -> [Date] {
        var step = 1
        while Double(step) < least, step < Int.max / 2 {
            step *= 2
        }
        var times: [Date] = []
        var time = calendar.startOfDay(for: span.lowerBound)
        while time <= span.upperBound {
            if span.contains(time) {
                times.append(time)
            }
            guard let next = calendar.date(byAdding: .day, value: step, to: time), next > time else { break }
            time = next
        }
        return times
    }
}
