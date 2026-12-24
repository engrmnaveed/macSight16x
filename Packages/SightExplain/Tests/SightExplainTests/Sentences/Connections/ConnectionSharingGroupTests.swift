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
            #expect((groups.flatMap(\.self) + rest).map(\.id).sorted() == bursts.map(\.id).sorted())
            let whole = Sharing.lines(bursts, verb)
            #expect(whole.count == groups.count + rest.count)
            #expect(groups.contains { $0.count > 1 }, "a day with nothing shared says nothing")
            for group in groups {
                let alone = Sharing.lines(group, verb)
                #expect(alone.count == 1 && whole.contains(alone[0]), "seed \(seed)")
            }
        }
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
    /// shared by another rule.
    private static func day(seed: UInt64) throws -> [Burst] {
        var random = SplitMix(seed: seed)
        let programs = try [
            Subjects.registered("Claude Code"), Subjects.registered("Cursor"), Subjects.observed("Safari"),
        ]
        return try (1 ... 60).map { id in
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
