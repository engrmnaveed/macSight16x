// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a line opens to beside a gap in what Sight saw (views.md §12.4). A time that runs over a gap is only ever one
/// connection's, which looks found at both ends of it: never two connections' that are joined on a line, and never one
/// connection's that was gone when Sight could look again.
struct ConnectionAcrossGapTests {
    /// One connection as looks find it, in seconds of the day.
    struct Seen {
        let place: UInt8
        let first: Double
        /// The last look that found it.
        let last: Double
        /// The look that found it gone, or `nil` while it is open.
        var gone: Double?

        /// Whether looks found it at both ends of a gap.
        func isAcross(_ gap: ClosedRange<Double>) -> Bool {
            first <= gap.lowerBound && last >= gap.upperBound
        }
    }

    private static let nine = 9 * 3600.0

    /// 9:15 to 9:30.
    private static let gap = nine + 900 ... nine + 1800

    /// The lines of one program's connections at a time of the day, through the grouper as the page has them.
    private static func lines(_ seen: [Seen], gaps: [ClosedRange<Double>], at now: Double) throws -> [ConnectionLine] {
        let agent = try Subjects.registered("Claude Code")
        let records = try seen.flatMap { one in
            let record = try LedgerSummarySampledTests.record(agent, ConnectionSharingTests.place(one.place)).with {
                ($0.firstSeen, $0.lastSeen, $0.end) = (one.first, one.last, one.gone)
            }
            return try [record.open(at: one.first).input, record.input]
        }
        let unseen = try gaps.map { try Marks.gap($0.lowerBound, $0.upperBound) }
        let bursts = BurstGrouper.group(records + unseen + [Marks.watermark(now)])
        let watermark = Marks.watermark(at: now)
        return ConnectionTimeline.sharing(
            bursts, at: watermark, context: Words.context, verb: .connected,
            gaps: unseen.compactMap { input in
                if case let .gap(gap) = input {
                    gap
                } else {
                    nil
                }
            }
        ).lines.compactMap { shared in
            ConnectionTimeline.sharedLine(shared.bursts, at: watermark, context: Words.context, verb: .connected)
        }.sorted { $0.time < $1.time }
    }

    /// The times of an address in a line, in seconds after 9 AM.
    private static func times(_ line: ConnectionLine, _ place: UInt8) -> [Double?]? {
        line.addresses?.listed.first { $0.text == "198.51.100.\(place)" }.map { address in
            [address.first, address.last].map { $0?.timeIntervalSince(Clock.at(nine)) }
        }
    }

    // MARK: Fixed days

    @Test func `one connection found at both ends of a gap has one time over it`() throws {
        let lines = try Self.lines([
            Seen(place: 1, first: Self.nine + 600, last: Self.nine + 2400, gone: Self.nine + 2405),
            Seen(place: 2, first: Self.nine + 660, last: Self.nine + 720, gone: Self.nine + 725),
        ], gaps: [Self.gap], at: Self.nine + 3600)
        #expect(lines.count == 1)
        #expect(try Self.times(#require(lines.first), 1) == [600, 2400])
    }

    /// The same address before the gap and after it is two connections, and each line has its own.
    @Test func `two connections to one address on the two sides of a gap have two times`() throws {
        let lines = try Self.lines([
            Seen(place: 1, first: Self.nine + 600, last: Self.nine + 900, gone: Self.nine + 1800),
            Seen(place: 2, first: Self.nine + 660, last: Self.nine + 720, gone: Self.nine + 725),
            Seen(place: 1, first: Self.nine + 1800, last: Self.nine + 2400, gone: Self.nine + 2405),
            Seen(place: 2, first: Self.nine + 1860, last: Self.nine + 1920, gone: Self.nine + 1925),
        ], gaps: [Self.gap], at: Self.nine + 3600)
        #expect(lines.map { Self.times($0, 1) } == [[600, 900], [1800, 2400]])
    }

    /// A look finds a connection gone some time after the last that found it there, and over a gap that is long after:
    /// the line does not say that it was seen until then.
    @Test func `a connection gone when Sight could look again was seen until the gap`() throws {
        let lines = try Self.lines([
            Seen(place: 1, first: Self.nine + 600, last: Self.nine + 605, gone: Self.nine + 610),
            Seen(place: 1, first: Self.nine + 700, last: Self.nine + 900, gone: Self.nine + 1800),
            Seen(place: 2, first: Self.nine + 660, last: Self.nine + 660, gone: Self.nine + 665),
        ], gaps: [Self.gap], at: Self.nine + 3600)
        #expect(lines.count == 1)
        #expect(try Self.times(#require(lines.first), 1) == [600, 900])
        #expect(try Self.times(#require(lines.first), 2) == [660, 660], "one look has one time")
    }

    // MARK: Seeded days

    /// Two hours of looks every five seconds with three gaps, one of them no longer than three looks, and sixty
    /// connections to four addresses, so that each address is connected to again and again on both sides of each gap.
    /// Most are short, some are not, and some were last seen by the look a long gap starts at.
    @Test(arguments: (1 ... 40).map(UInt64.init))
    func `no time runs over a gap that no one connection was found on both sides of`(seed: UInt64) throws {
        let (long, short) = ([Self.gap, Self.nine + 4800 ... Self.nine + 4860], Self.nine + 3000 ... Self.nine + 3015)
        let gaps = long + [short]
        let looks = stride(from: Self.nine, through: Self.nine + 7200, by: 5).filter { look in
            !gaps.contains { $0.lowerBound < look && look < $0.upperBound }
        }
        var random = SplitMix(seed: seed)
        // The look each long gap starts at, which is the last that found some of them.
        let starts = long.compactMap { looks.firstIndex(of: $0.lowerBound) }
        let seen = (0 ..< 60).map { number in
            let length = Int.random(in: 0 ... (number % 8 == 0 ? 400 : 40), using: &random)
            let last = number % 5 == 0 ? starts[number % 2] : min(
                Int.random(in: 0 ..< looks.count - 1, using: &random) + length, looks.count - 1
            )
            let first = max(0, last - length)
            return Seen(
                place: UInt8.random(in: 1 ... 4, using: &random), first: looks[first], last: looks[last],
                gone: last + 1 < looks.count ? looks[last + 1] : nil
            )
        } + [Seen(place: 1, first: long[0].lowerBound, last: long[0].upperBound, gone: long[0].upperBound + 5)]
        let lines = try Self.lines(seen, gaps: gaps, at: looks[looks.count - 1])
        var across = 0
        for line in lines {
            for place in UInt8(1) ... 4 {
                guard let times = Self.times(line, place), let first = times[0] else { continue }
                let (from, to) = (Self.nine + first, times[1].map { Self.nine + $0 } ?? looks[looks.count - 1])
                for gap in long where from <= gap.lowerBound && to >= gap.upperBound {
                    across += 1
                    #expect(seen.contains { $0.place == place && $0.isAcross(gap) }, "seed \(seed), \(place), \(gap)")
                }
            }
        }
        #expect(across > 0, "a day with no time over a gap says nothing")
        for (one, gap) in seen.flatMap({ one in long.map { (one, $0) } }) where one.isAcross(gap) {
            #expect(lines.contains { line in
                Self.times(line, one.place).map { times in
                    times[0].map { Self.nine + $0 <= one.first } == true
                        && (times[1].map { Self.nine + $0 >= one.last } ?? true)
                } == true
            }, "and each such connection has its time: seed \(seed)")
        }
    }
}
