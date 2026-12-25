// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Which gaps in what Sight saw end a line of a day of addresses (`LineShare.partings(by:)`): each time nobody looked
/// for longer than fifteen seconds, three looks, and no shorter one.
extension ConnectionSharingTests {
    /// A gap between two seconds after the start.
    private static func gap(
        _ from: Double, _ to: Double, _ reason: Observed<GapReason> = .known(.fellBehind)
    ) throws -> StreamGap {
        try #require(StreamGap(
            stream: .connections, from: start.addingTimeInterval(from), to: start.addingTimeInterval(to),
            reason: reason
        ))
    }

    /// One program's bursts, first seen at seconds after the start, numbered from 1 in the order given.
    private static func bursts(_ seconds: [Double], open: Bool = false) throws -> [Burst] {
        let agent = try Subjects.registered("Claude Code")
        return try seconds.enumerated().map { place, second in
            try seen(UInt64(place + 1), by: agent, at: second / 60, to: Self.place(UInt8(place + 1)), open: open)
        }
    }

    /// A line that went on over a gap would say of a time nobody looked that a program was connected in it. It is so
    /// whether or not Sight knows why it could not look.
    @Test func `a line ends where Sight could not see`() throws {
        let bursts = try Self.bursts([60, 540, 1260, 2340, 3000])
        let gaps = try [Self.gap(600, 1200, .known(.notRunning)), Self.gap(2400, 2700, .unknown(.notReported))]
        #expect(try Self.groups(bursts, in: "UTC") == [[1, 2, 3, 4, 5]])
        #expect(try Self.groups(bursts, in: "UTC", gaps: gaps) == [[1, 2], [3, 4], [5]])
        #expect(try Self.groups(bursts, in: "UTC", gaps: gaps.reversed()) == [[1, 2], [3, 4], [5]])
        #expect(
            try Self.groups(bursts, in: "UTC", gaps: [Self.gap(-1800, -1200), Self.gap(4200, 4800)])
                == [[1, 2, 3, 4, 5]],
            "a gap before or after them parts nothing"
        )
    }

    /// A gap starts at a look and ends at one, and what each found has the time of that look. So a connection first
    /// seen at the very moment a gap starts was seen before it, and one at the moment it ends after it.
    @Test func `what the look before a gap found is before it, and what the look after it found is after`() throws {
        let gaps = try [Self.gap(900, 1800)]
        #expect(try Self.groups(Self.bursts([900, 2400, 3000]), in: "UTC", gaps: gaps) == [[1], [2, 3]])
        #expect(try Self.groups(Self.bursts([300, 900, 1800, 2400]), in: "UTC", gaps: gaps) == [[1, 2], [3, 4]])
        let lines = try ConnectionTimeline.sharing(
            Self.bursts([900, 2400, 3000]), at: ConnectionTimelineTests.watermark, context: Words.context,
            verb: .connected, gaps: gaps
        ).lines
        // What a line opens to says no more: no address of it was seen on both sides.
        #expect(lines.count == 2 && lines.allSatisfy { line in
            Set(line.bursts.map { $0.firstSighting.time <= gaps[0].from }).count == 1
        })
    }

    /// A look that comes a little late leaves a gap too, and it is not worth a line of its own for every program.
    @Test(arguments: [(7.0, false), (15, false), (15.5, true), (16, true), (600, true)])
    func `a gap ends a line where it is longer than three looks`(seconds: Double, parts: Bool) throws {
        let bursts = try Self.bursts([600, 1800])
        let groups: [[UInt64]] = parts ? [[1], [2]] : [[1, 2]]
        for reason in [Observed.known(GapReason.fellBehind), .known(.notRunning), .unknown(.notReported)] {
            #expect(try Self.groups(bursts, in: "UTC", gaps: [Self.gap(900, 900 + seconds, reason)]) == groups)
        }
    }

    /// Where every look comes late one gap follows the next, with a look between them: at no time did nobody look for
    /// longer than one of them.
    @Test func `short gaps with a look between them end no line, however many there are`() throws {
        let bursts = try Self.bursts([600, 1800])
        let gaps = try (0 ..< 40).map { try Self.gap(900 + Double($0) * 7, 907 + Double($0) * 7) }
        #expect(try Self.groups(bursts, in: "UTC", gaps: gaps) == [[1, 2]])
        // One of them is long, and what the look before it found is before it.
        let found = try Self.bursts([600, 907, 1800])
        #expect(try Self.groups(found, in: "UTC", gaps: gaps.prefix(1) + [Self.gap(907, 1500)]) == [[1, 2], [3]])
    }

    /// From when Sight stopped to when it started again it was not running, and from there to its first look it had not
    /// begun to look: two gaps, and one time in which nobody looked. So are two gaps that overlap.
    @Test func `gaps with no look between them are one time`() throws {
        let bursts = try Self.bursts([600, 1800])
        for (second, parts) in [(4.0, false), (5, false), (8, true)] {
            let gaps = try [
                Self.gap(910, 910 + second, .known(.notLooking)), Self.gap(900, 910, .known(.notRunning)),
            ]
            let groups: [[UInt64]] = parts ? [[1], [2]] : [[1, 2]]
            #expect(try Self.groups(bursts, in: "UTC", gaps: gaps) == groups, "\(second) seconds more")
        }
        #expect(try Self.groups(bursts, in: "UTC", gaps: [Self.gap(900, 910), Self.gap(908, 918)]) == [[1], [2]])
        #expect(try Self.groups(bursts, in: "UTC", gaps: [Self.gap(900, 910), Self.gap(902, 908)]) == [[1, 2]])
        // What was seen where the second starts is on the far side of the first and the near side of the second.
        let between = try Self.bursts([600, 905, 1800])
        let gaps = try [Self.gap(900, 910), Self.gap(905, 1500)]
        #expect(try Self.groups(between, in: "UTC", gaps: gaps) == [[1], [2], [3]])
    }

    /// A gap that starts and ends inside a longer one does not end the longer one's time: a third that starts before
    /// that has ended is of the same time still.
    @Test func `a short gap inside a longer one leaves its end where it is`() throws {
        let bursts = try Self.bursts([600, 1800])
        // Twelve seconds, a gap of two inside them, and one that goes on for four after them.
        let gaps = try [Self.gap(900, 912), Self.gap(902, 904), Self.gap(911, 916)]
        for order in [gaps, gaps.reversed()] {
            #expect(try Self.groups(bursts, in: "UTC", gaps: order) == [[1], [2]], "16 seconds in all")
            #expect(Self.told(order) == [900, 902, 911])
        }
        let shorter = try [Self.gap(900, 912), Self.gap(902, 904), Self.gap(911, 915)]
        #expect(try Self.groups(bursts, in: "UTC", gaps: shorter) == [[1, 2]], "15 seconds in all")
        #expect(Self.told(shorter).isEmpty)
    }

    // MARK: Which gaps have a line of their own

    /// The seconds after the start at which each gap told starts, in order.
    private static func told(_ gaps: [StreamGap], verb: ConnectionVerb = .connected) -> [Double] {
        ConnectionTimeline.gapsToTell(gaps, verb: verb).map { $0.from.timeIntervalSince(start) }.sorted()
    }

    /// A gap that ends no line tells a person nothing: the page says once that short connections can be missed.
    @Test func `a gap no longer than three looks has no line of its own, however many there are`() throws {
        for (seconds, isTold) in [(0.0, false), (7, false), (15, false), (15.5, true), (600, true)] {
            for reason in Marks.reasons {
                #expect(try Self.told([Self.gap(900, 900 + seconds, reason)]) == (isTold ? [900] : []), "\(seconds)")
            }
        }
        let late = try (0 ..< 40).map { try Self.gap(900 + Double($0) * 7, 907 + Double($0) * 7) }
        #expect(try Self.told(late + [Self.gap(2000, 2600), Self.gap(3000, 3015)]) == [2000])
    }

    /// A short gap beside a long one, with no look between them, is of the same time, which the long one tells. Where
    /// none of them is long and the time is, they tell it: it ends a line, and the page says why.
    @Test func `a short gap is told only where it ends a line with no long one beside it`() throws {
        let night = try Self.gap(-3600, 900, .known(.notRunning))
        let start = try Self.gap(900, 908, .known(.notLooking))
        #expect(Self.told([start, night]) == [-3600])
        let quit = try Self.gap(890, 900, .known(.notRunning))
        #expect(Self.told([start, quit]) == [890, 900])
        #expect(try Self.told([quit, Self.gap(900, 905, .known(.notLooking))]).isEmpty, "15 seconds in all")
    }

    /// Where a source sees each connection as it is made, the page does not say that short ones can be missed, so
    /// every gap says so for itself.
    @Test func `on a day that is not of looks alone every gap has its line`() throws {
        let gaps = try [Self.gap(900, 907), Self.gap(1200, 1800), Self.gap(907, 915, .known(.notLooking))]
        #expect(Self.told(gaps, verb: .talking) == [900, 907, 1200])
        #expect(Self.told(gaps) == [1200])
    }

    /// What is open now is open whenever it was first seen.
    @Test func `what is open now is one line whatever came between`() throws {
        let bursts = try Self.bursts([60, 1800, 4200], open: true)
        #expect(try Self.groups(bursts, in: "UTC", gaps: [Self.gap(600, 1200)]) == [[1, 2, 3]])
    }
}
