// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Where everything on a session's timeline goes, for a lane of a width (B7; views.md §14.8). Pure: the same timeline,
/// width and calendar give the same layout, and nothing here draws.
///
/// The scales are honest, and what each one is can be said in a sentence:
/// - every line of the Commands lane stands for the same number of commands, so a busier stretch has more of them;
/// - a bar is as high as its amount against the tallest bar's, from zero, in proportion;
/// - a figure that is not known draws nothing and breaks the line the bars stand on, and `hasUnknown` says there is
///   one.
struct SessionTimelineLayout: Equatable {
    /// One or more marks of a kind, drawn as one glyph and one word.
    struct Mark: Equatable {
        let notice: ActivityLine.Notice
        /// How many it stands for.
        let count: Int
        /// The middle of its glyph, which is the time of the first.
        let middle: CGFloat
        /// Whether its word stands before the glyph, near the lane's trailing edge.
        let isFlipped: Bool
        /// Its row above the bars, from the top.
        let row: Int

        /// Where the width it is given starts, with its glyph at the near end of it.
        var leading: CGFloat {
            let half = SessionLayout.markGlyph / 2
            return isFlipped ? middle + half - SessionLayout.markRoom : middle - half
        }

        /// How far down its row is.
        var top: CGFloat {
            CGFloat(row) * SessionLayout.markRow
        }
    }

    /// One or more reads, drawn as one diamond and one line of words.
    struct Read: Equatable {
        /// The first read's place in the timeline's reads.
        let first: Int
        /// How many it stands for.
        let count: Int
        /// The middle of its diamond, which is the time of the first.
        let middle: CGFloat
        /// Whether its words stand before the diamond.
        let isFlipped: Bool
        /// Its row in the lane, from the top.
        let row: Int
        /// How wide its words may be before they wrap.
        let room: CGFloat

        /// Where the diamond starts.
        var diamondLeading: CGFloat {
            middle - SessionLayout.diamond / 2
        }

        /// Where its words' room starts.
        var wordsLeading: CGFloat {
            isFlipped ? middle - SessionLayout.readIndent - room : middle + SessionLayout.readIndent
        }
    }

    /// The lines of the Commands lane.
    let commands: SessionCommandLines
    /// The bars of the Network lane.
    let network: SessionNetworkBars
    /// What was new, held or stopped.
    let marks: [Mark]
    /// The sensitive files read.
    let reads: [Read]
    /// The times between the span's two ends.
    let ticks: [SessionAxis.Tick]
    /// Whether the span's start is written: not when the span has no length, where it would say the end's time twice.
    let showsStart: Bool

    /// Whether a count or an amount is not known, so that nothing is drawn for it.
    var hasUnknown: Bool {
        commands.hasUnknown || network.hasUnknown
    }

    /// How many rows the marks take above the bars.
    var markRows: Int {
        marks.map { $0.row + 1 }.max() ?? 0
    }

    /// How many rows the reads take in their lane.
    var readRows: Int {
        reads.map { $0.row + 1 }.max() ?? 0
    }

    /// Lays a timeline out in a lane.
    ///
    /// - Parameters:
    ///   - timeline: What to lay out.
    ///   - width: The lane's width.
    ///   - calendar: The calendar the axis finds its round times in, in the person's time zone.
    init(_ timeline: AgentSessionTimeline, width: CGFloat, calendar: Calendar) {
        let scale = SessionTimeScale(span: timeline.span, width: width)
        commands = SessionCommandLines(timeline.commands, scale: scale)
        network = SessionNetworkBars(timeline.network, scale: scale)
        marks = Self.marks(timeline.network, scale: scale)
        reads = Self.reads(timeline.files, scale: scale)
        ticks = SessionAxis.ticks(scale: scale, calendar: calendar, today: timeline.today)
        showsStart = scale.duration > 0
    }

    /// The marks: those of one kind that are too close together become one with how many, and those of different kinds
    /// that would run into each other take a row each.
    private static func marks(_ network: AgentSessionTimeline.Network, scale: SessionTimeScale) -> [Mark] {
        guard case let .seen(_, _, all, _) = network else { return [] }
        let groups = ActivityLine.Notice.allCases.flatMap { notice in
            SessionCluster.clusters(
                all.filter { $0.notice == notice }.map { scale.place(of: $0.time) },
                room: SessionLayout.markRoom,
                lead: SessionLayout.markGlyph / 2,
                width: scale.width
            ).map { (notice: notice, cluster: $0) }
        }.sorted { $0.cluster.place < $1.cluster.place }
        let rows = SessionCluster.rows(groups.map(\.cluster))
        return zip(groups, rows).map { group, row in
            Mark(
                notice: group.notice,
                count: group.cluster.members.count,
                middle: group.cluster.place,
                isFlipped: group.cluster.isFlipped,
                row: row
            )
        }
    }

    /// The reads: those too close together become one with how many. A read's words may run to the next one in its row,
    /// or to the end of the lane.
    private static func reads(_ files: AgentSessionTimeline.Files, scale: SessionTimeScale) -> [Read] {
        guard case let .seen(all, _) = files else { return [] }
        let clusters = SessionCluster.clusters(
            all.map { scale.place(of: $0.time) },
            room: SessionLayout.readRoom,
            lead: SessionLayout.diamond / 2,
            width: scale.width
        )
        let rows = SessionCluster.rows(clusters)
        return clusters.indices.map { place in
            let cluster = clusters[place]
            let others = clusters.indices.filter { rows[$0] == rows[place] && $0 != place }.map { clusters[$0].extent }
            let edge = cluster.isFlipped
                ? others.map(\.upperBound).filter { $0 <= cluster.place }.max() ?? 0
                : others.map(\.lowerBound).filter { $0 >= cluster.place }.min() ?? scale.width
            return Read(
                first: cluster.members.first ?? 0,
                count: cluster.members.count,
                middle: cluster.place,
                isFlipped: cluster.isFlipped,
                row: rows[place],
                room: max(0, abs(edge - cluster.place) - SessionLayout.readIndent)
            )
        }
    }
}

/// The lines of the Commands lane (B7: the density bands): in each stretch as many as its commands need at one number a
/// line, evenly apart.
///
/// That number is the smallest of 1, 2, 5, 10, 20, 50 and so on that keeps the lines of every stretch at least
/// `SessionLayout.commandPeriod` apart. It is one number for the whole lane, so two stretches can be compared.
struct SessionCommandLines: Equatable {
    /// A stretch with commands in it, and where it is.
    private struct Band {
        let start: CGFloat
        let width: CGFloat
        let count: Int
    }

    /// The leading edges of the lines.
    let lines: [CGFloat]
    /// How many commands a line stands for at most, or `nil` where no line is drawn.
    let perLine: Int?
    /// Whether how many ran in a stretch is not known.
    let hasUnknown: Bool

    /// Lays the lane out. One that was not watched has no line.
    init(_ commands: AgentSessionTimeline.Commands, scale: SessionTimeScale) {
        var bands: [Band] = []
        var hasUnknown = false
        if case let .seen(all, _) = commands {
            for band in all {
                guard let part = scale.part(from: band.start, to: band.end) else { continue }
                // A negative count cannot be right, so it is not known.
                guard case let .known(count) = band.count, count >= 0 else {
                    hasUnknown = true
                    continue
                }
                if count > 0 {
                    bands.append(Band(start: part.start, width: part.width, count: count))
                }
            }
        }
        self.hasUnknown = hasUnknown
        guard !bands.isEmpty else {
            (lines, perLine) = ([], nil)
            return
        }
        let number = Self.roundNumbers.first { number in
            bands.allSatisfy { band in
                let lines = Self.lineCount(band.count, perLine: number)
                return lines == 1 || CGFloat(lines) * SessionLayout.commandPeriod <= band.width
            }
        } ?? Int.max
        let last = max(0, scale.width - SessionLayout.commandLine)
        perLine = number
        lines = bands.flatMap { band in
            let count = Self.lineCount(band.count, perLine: number)
            return (0 ..< count).map { place in
                min(last, SessionTimeScale.pixel(band.start + CGFloat(place) * band.width / CGFloat(count)))
            }
        }
    }

    /// How many lines so many commands take, with one more for what is left over.
    private static func lineCount(_ count: Int, perLine: Int) -> Int {
        count / perLine + (count % perLine == 0 ? 0 : 1)
    }

    /// 1, 2, 5, 10, 20, 50 and so on, as far as an `Int` goes.
    private static let roundNumbers: [Int] = {
        var numbers: [Int] = []
        var power = 1
        while power <= Int.max / 100 {
            numbers += [power, 2 * power, 5 * power]
            power *= 10
        }
        return numbers
    }()
}

/// The bars of the Network lane (B7), each as high as its amount against the tallest's, which is
/// `SessionLayout.barHeight`. A slice where nothing moved has none, and one where anything did is at least
/// `SessionLayout.barLeast` high, so that it is not taken for nothing.
struct SessionNetworkBars: Equatable {
    /// A bar, and where it starts from the lane's leading edge.
    struct Bar: Equatable {
        let leading: CGFloat
        let width: CGFloat
        let height: CGFloat
    }

    /// A slice whose amount is known, or known in part, and where it is.
    private struct Slice {
        let bar: AgentSessionTimeline.Bar
        let start: CGFloat
        let width: CGFloat
        let bytes: Int64
    }

    /// A stretch of the line the bars stand on, from the lane's leading edge.
    struct Ground: Equatable {
        let start: CGFloat
        let end: CGFloat
    }

    /// The bars, in the order given.
    let bars: [Bar]
    /// The line the bars stand on: the whole lane but for the slices that are not known at all, where it is broken, so
    /// that one of those is not taken for a quiet one.
    let ground: [Ground]
    /// The slice the tallest bar stands for, or `nil` where no bar is drawn.
    let tallest: AgentSessionTimeline.Bar?
    /// Whether a slice other than the tallest is known only in part. The tallest's amount says so itself.
    let hasLowerBounds: Bool
    /// Whether how much went on in a slice is not known at all.
    let hasUnknown: Bool

    /// Lays the lane out. One that was not watched has no bar.
    init(_ network: AgentSessionTimeline.Network, scale: SessionTimeScale) {
        var slices: [Slice] = []
        var unknown: [Ground] = []
        if case let .seen(all, _, _, _) = network {
            for bar in all {
                guard let part = scale.part(from: bar.start, to: bar.end) else { continue }
                if let bytes = bar.amount.known {
                    slices.append(Slice(bar: bar, start: part.start, width: part.width, bytes: bytes))
                } else {
                    unknown.append(Ground(
                        start: SessionTimeScale.pixel(part.start),
                        end: SessionTimeScale.pixel(part.start + part.width)
                    ))
                }
            }
        }
        hasUnknown = !unknown.isEmpty
        ground = Self.ground(without: unknown, width: scale.width)
        let most = slices.indices.filter { slices[$0].bytes > 0 }.max { slices[$0].bytes < slices[$1].bytes }
        hasLowerBounds = slices.indices.contains { $0 != most && slices[$0].bar.amount.isLowerBound }
        guard let most else {
            (bars, tallest) = ([], nil)
            return
        }
        let whole = Double(slices[most].bytes)
        tallest = slices[most].bar
        bars = slices.filter { $0.bytes > 0 }.map { slice in
            let width = max(SessionLayout.barLeast, SessionTimeScale.pixel(slice.width - SessionLayout.barGap))
            return Bar(
                // One in the span's last moments stands inside the lane's end, as the command lines do.
                leading: max(0, min(SessionTimeScale.pixel(slice.start), scale.width - width)),
                width: width,
                height: max(SessionLayout.barLeast, SessionLayout.barHeight * CGFloat(Double(slice.bytes) / whole))
            )
        }
    }

    /// What is left of a lane without some parts of it.
    private static func ground(without parts: [Ground], width: CGFloat) -> [Ground] {
        var left: [Ground] = []
        var start: CGFloat = 0
        for part in parts.sorted(by: { $0.start < $1.start }) {
            if part.start > start {
                left.append(Ground(start: start, end: part.start))
            }
            start = max(start, part.end)
        }
        return start < width ? left + [Ground(start: start, end: width)] : left
    }
}
