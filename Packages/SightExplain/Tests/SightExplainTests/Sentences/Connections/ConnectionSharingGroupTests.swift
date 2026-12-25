// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// Whoever keeps a day's lines keeps each group's that `ConnectionTimeline.sharing` gives, over seeded days of several
/// programs, places and tools.
struct ConnectionSharingGroupTests {
    typealias Sharing = ConnectionSharingTests

    /// Every burst is in one group or in the rest, and a group alone makes the line the whole day has.
    @Test(arguments: (1 ... 40).map(UInt64.init))
    func `each group alone makes the line it makes among the rest`(seed: UInt64) throws {
        let bursts = try Self.day(seed: seed)
        for verb in ConnectionVerb.allCases {
            let (groups, rest) = ConnectionTimeline.sharing(
                bursts, at: ConnectionTimelineTests.watermark, context: Words.context, verb: verb
            )
            #expect((groups.flatMap(\.bursts) + rest).map(\.id).sorted() == bursts.map(\.id).sorted())
            #expect(Set(groups.map(\.key)).count == groups.count, "no two lines have one key")
            let whole = Sharing.lines(bursts, verb)
            #expect(whole.count == groups.count + rest.count)
            #expect(groups.contains { $0.bursts.count > 1 }, "a day with nothing shared says nothing")
            for group in groups {
                let alone = Sharing.lines(group.bursts, verb)
                #expect(alone.count == 1 && whole.contains(alone[0]), "seed \(seed)")
            }
        }
    }

    /// Every line of what is over stands in the hour all of it was first seen in, and none goes on over a gap longer
    /// than three looks. A gap starts at a look, so as in the product some of what a day has was first seen at the very
    /// moment a gap starts, which is before it, and some as it ends.
    @Test(arguments: (1 ... 40).map(UInt64.init))
    func `each line is of the hour it stands in, and on one side of each long gap`(seed: UInt64) throws {
        func gaps(at minutes: [Double], of seconds: Double) throws -> [StreamGap] {
            try minutes.map { from in
                let from = Sharing.start.addingTimeInterval(from * 60)
                return try #require(StreamGap(
                    stream: .connections, from: from, to: from.addingTimeInterval(seconds), reason: .known(.fellBehind)
                ))
            }
        }
        let (long, short) = try (gaps(at: [-150, -61, 5], of: 540), gaps(at: [-170, -100, -30, 25], of: 7))
        let calendar = Words.context.formatter.calendar
        let groups = try ConnectionTimeline.sharing(
            Self.day(seed: seed, alsoAt: long.flatMap { [$0.from, $0.to] }),
            at: ConnectionTimelineTests.watermark, context: Words.context, verb: .connected,
            gaps: short + long
        ).lines
        var (parted, over) = (0, 0)
        for group in groups where group.bursts.allSatisfy({ $0.openConnections == 0 }) {
            let line = try #require(Sharing.lines(group.bursts).first)
            let hour = calendar.clockHour(holding: line.time)
            let firsts = group.bursts.map(\.firstSighting.time)
            #expect(firsts.allSatisfy { hour.start <= $0 && $0 < hour.end }, "seed \(seed)")
            for gap in long {
                #expect(Set(firsts.map { $0 <= gap.from }).count == 1, "seed \(seed)")
                parted += gap.from > hour.start && gap.from < hour.end ? 1 : 0
            }
            over += short.count { gap in Set(firsts.map { $0 <= gap.from }).count == 2 }
        }
        #expect(parted > 0, "no line near a gap says nothing")
        #expect(over > 0, "nor does a day in which no line goes on over a short one")
    }

    /// Whatever order the bursts come in.
    @Test(arguments: (1 ... 10).map(UInt64.init))
    func `the lines do not go by the order the bursts are given in`(seed: UInt64) throws {
        let bursts = try Self.day(seed: seed)
        var random = SplitMix(seed: seed)
        let lines = Sharing.lines(bursts)
        for _ in 0 ..< 5 {
            #expect(Sharing.lines(bursts.shuffled(using: &random)) == lines, "seed \(seed)")
        }
    }

    /// Sixty bursts of three programs over four hours, one in six still open, none to a service, so that no line is
    /// shared by another rule. Each program also has one that is over from each of the `moments`.
    private static func day(seed: UInt64, alsoAt moments: [Date] = []) throws -> [Burst] {
        var random = SplitMix(seed: seed)
        let programs = try [
            Subjects.registered("Claude Code"), Subjects.registered("Cursor"), Subjects.observed("Safari"),
        ]
        let found = try moments.flatMap { moment in programs.map { (moment, $0) } }.enumerated().map { place, one in
            try Sharing.seen(
                UInt64(61 + place), by: one.1, at: one.0.timeIntervalSince(Sharing.start) / 60,
                to: Sharing.place(UInt8(place + 10))
            )
        }
        return try found + (1 ... 60).map { id in
            let last = UInt8.random(in: 1 ... 9, using: &random)
            let destination = switch Int.random(in: 0 ... 5, using: &random) {
            case 0: Places.thisMac(UInt16(last))
            case 1: Destination.notKept
            case 2: try Sharing.place(last, .notReported)
            default: try Sharing.place(last)
            }
            return Sharing.seen(
                UInt64(id),
                by: programs[Int.random(in: 0 ... 2, using: &random)],
                at: Double.random(in: -200 ... 40, using: &random),
                to: destination,
                for: Double.random(in: 0 ... 900, using: &random),
                open: Int.random(in: 0 ... 5, using: &random) == 0,
                tools: Bool.random(using: &random) ? [] : ["npm"]
            )
        }
    }
}
