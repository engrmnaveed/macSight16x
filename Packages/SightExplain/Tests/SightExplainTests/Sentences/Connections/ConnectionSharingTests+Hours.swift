// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The time one line of a day of addresses covers (`ConnectionTimeline.sharing`): an hour of the clock, as the person's
/// clock shows it, and never a time in which Sight could not see.
extension ConnectionSharingTests {
    /// Whole hours apart from the start, 9 AM: what was first seen from an hour's first moment up to the next hour's.
    @Test func `what a program was connected to in an hour of the clock is one line, at its first moment`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [
            Self.seen(1, by: agent, at: -0.01, to: Self.place(1)),
            Self.seen(2, by: agent, at: 0, to: Self.place(2)),
            Self.seen(3, by: agent, at: 31, to: Self.place(3)),
            Self.seen(4, by: agent, at: 59.99, to: Self.place(4)),
            Self.seen(5, by: agent, at: 60, to: Self.place(5)),
        ]
        #expect(try Self.read(bursts) == [
            "60 Claude Code was connected to \(Self.phrase(Self.place(5))).",
            "0 Claude Code was connected to 3 addresses.",
            "0 Claude Code was connected to \(Self.phrase(Self.place(1))).",
        ])
        #expect(Self.lines(bursts).map(\.bursts) == [[5], [2, 3, 4], [1]].map { $0.map(BurstID.init(serial:)) })
        #expect(Self.read(bursts.reversed()) == Self.read(bursts), "whatever order they come in")
    }

    /// A program that never rests has a line for each hour, so its number never grows without end, and the first and
    /// the last are of the part of an hour it was seen in.
    @Test func `a program that never rests has a line for each hour`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try (0 ..< 26).map { place in
            try Self.seen(UInt64(place + 1), by: agent, at: 30 + Double(place) * 5, to: Self.place(UInt8(place + 1)))
        }
        // Every five minutes from 9:30 to 11:35.
        #expect(Self.read(bursts) == [
            "120 Claude Code was connected to 8 addresses.",
            "60 Claude Code was connected to 12 addresses.",
            "30 Claude Code was connected to 6 addresses.",
        ])
    }

    /// Its line stands where it was first seen, and takes nothing of the hour it goes on into.
    @Test func `a connection that goes on into the next hour stays in the one it was first seen in`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [
            Self.seen(1, by: agent, at: 50, to: Self.place(1), for: 40 * 60),
            Self.seen(2, by: agent, at: 61, to: Self.place(2)),
        ]
        #expect(try Self.read(bursts) == [
            "61 Claude Code was connected to \(Self.phrase(Self.place(2))).",
            "50 Claude Code was connected to \(Self.phrase(Self.place(1))).",
        ])
    }

    // MARK: Whose clock

    /// The groups of a day's bursts by the clock of a time zone, each as the serials of its bursts, the oldest first.
    private static func groups(_ bursts: [Burst], in zone: String, gaps: [StreamGap] = []) throws -> [[UInt64]] {
        let context = try SentenceContext(
            reserved: Words.context.reserved,
            suffixes: Words.context.suffixes,
            formatter: SightFormatter(
                locale: Locale(identifier: "en_US"),
                calendar: Calendar(identifier: .gregorian),
                timeZone: #require(TimeZone(identifier: zone))
            )
        )
        let (lines, rest) = ConnectionTimeline.sharing(
            bursts, at: ConnectionTimelineTests.watermark, context: context, verb: .connected, gaps: gaps
        )
        #expect(rest.isEmpty)
        #expect(Set(lines.map(\.key)).count == lines.count, "each line has a key of its own")
        return lines.map { $0.bursts.map(\.id.serial) }.sorted { $0[0] < $1[0] }
    }

    /// Four connections a quarter of an hour apart: which of them share a line goes by the clock on the wall.
    @Test func `the hour is the one the person's clock shows`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try (1 ... 4).map {
            try Self.seen($0, by: agent, at: Double($0) * 15 - 14, to: Self.place(UInt8($0)))
        }
        #expect(try Self.groups(bursts, in: "UTC") == [[1, 2, 3, 4]])
        #expect(try Self.groups(bursts, in: "Asia/Karachi") == [[1, 2, 3, 4]])
        #expect(try Self.groups(bursts, in: "Asia/Kolkata") == [[1, 2], [3, 4]], "half an hour from UTC")
        #expect(try Self.groups(bursts, in: "Asia/Kathmandu") == [[1], [2, 3, 4]], "three quarters of an hour")
    }

    /// New York's clock goes back at 2 AM on 1 November 2026 and shows 1 AM twice.
    @Test func `the hour that comes twice in autumn is two lines`() throws {
        let agent = try Subjects.registered("Claude Code")
        let first = try Date("2026-11-01T05:00:00Z", strategy: .iso8601).timeIntervalSince(Self.start) / 60
        let bursts = try [-1.0, 5, 55, 65, 115, 121].enumerated().map { place, minute in
            try Self.seen(UInt64(place + 1), by: agent, at: first + minute, to: Self.place(UInt8(place + 1)))
        }
        #expect(try Self.groups(bursts, in: "America/New_York") == [[1], [2, 3], [4, 5], [6]])
    }

    // MARK: Where Sight could not see

    private static func gap(
        _ from: Double, _ to: Double, _ reason: Observed<GapReason> = .known(.notRunning)
    ) throws -> StreamGap {
        try #require(StreamGap(
            stream: .connections, from: start.addingTimeInterval(from * 60), to: start.addingTimeInterval(to * 60),
            reason: reason
        ))
    }

    /// A line that went on over a gap would say of a time nobody looked that a program was connected in it.
    /// It is so whether or not Sight knows why it could not look.
    @Test func `a line ends where Sight could not see`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [1.0, 9, 21, 39, 50].enumerated().map { place, minute in
            try Self.seen(UInt64(place + 1), by: agent, at: minute, to: Self.place(UInt8(place + 1)))
        }
        let gaps = try [Self.gap(10, 20), Self.gap(40, 45, .unknown(.notReported))]
        #expect(try Self.groups(bursts, in: "UTC") == [[1, 2, 3, 4, 5]])
        #expect(try Self.groups(bursts, in: "UTC", gaps: gaps) == [[1, 2], [3, 4], [5]])
        #expect(try Self.groups(bursts, in: "UTC", gaps: gaps.reversed()) == [[1, 2], [3, 4], [5]])
        #expect(
            try Self.groups(bursts, in: "UTC", gaps: [Self.gap(-30, -20), Self.gap(70, 80)])
                == [[1, 2, 3, 4, 5]],
            "a gap before or after them parts nothing"
        )
    }

    /// What is open now is open whenever it was first seen.
    @Test func `what is open now is one line whatever came between`() throws {
        let agent = try Subjects.registered("Claude Code")
        let bursts = try [1.0, 30, 70].enumerated().map { place, minute in
            try Self.seen(UInt64(place + 1), by: agent, at: minute, to: Self.place(UInt8(place + 1)), open: true)
        }
        #expect(try Self.groups(bursts, in: "UTC", gaps: [Self.gap(10, 20)]) == [[1, 2, 3]])
    }

    // MARK: Which line it is

    /// The view holds an open line by its key while a day goes on, so what joins a line does not make it another.
    @Test func `a line keeps its key as connections join it, an older one too`() throws {
        let agent = try Subjects.registered("Claude Code")
        func key(_ bursts: [Burst]) throws -> [SharedLine.Key] {
            ConnectionTimeline.sharing(
                bursts, at: ConnectionTimelineTests.watermark, context: Words.context, verb: .connected
            ).lines.sorted { $0.bursts[0].firstSighting.time < $1.bursts[0].firstSighting.time }.map(\.key)
        }
        let line = try [Self.seen(5, by: agent, at: 20, to: Self.place(1))]
        let newer = try line + [Self.seen(6, by: agent, at: 30, to: Self.place(2))]
        // Open until now, and over: it was first seen before those the line had.
        let older = try newer + [Self.seen(2, by: agent, at: 10, to: Self.place(3), for: 25 * 60)]
        #expect(try key(line) == key(newer) && key(newer) == key(older))
        let next = try older + [Self.seen(7, by: agent, at: 65, to: Self.place(1))]
        #expect(try key(next).count == 2 && key(next).first == key(line).first)
        let open = try [Self.seen(8, by: agent, at: 40, to: Self.place(4), open: true)]
        #expect(try key(open) != key(line))
        #expect(try key(open) == key(open + [Self.seen(9, by: agent, at: 80, to: Self.place(5), open: true)]))
    }

    /// A line of connections not seen lately says anew each minute when it was, and is the same line.
    @Test func `a line of what was last seen a while ago keeps its key from minute to minute`() throws {
        let agent = try Subjects.registered("Claude Code")
        let burst = try Self.seen(1, by: agent, at: 1, to: Self.place(1), open: true, talking: .through(Self.start))
        let keys = [0.0, 60, 120].map { later in
            let now = SampleTime.now.addingTimeInterval(later)
            return ConnectionTimeline.sharing(
                [burst], at: SampleTime.watermark(now), context: Words.context, verb: .connected
            ).lines.map(\.key)
        }
        #expect(keys[0].count == 1 && Set(keys).count == 1)
    }
}
