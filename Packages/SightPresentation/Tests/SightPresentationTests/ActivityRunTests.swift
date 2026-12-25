// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// The runs the feed words apart (`ActivityWording.runs`): every burst in exactly one run, one subject a run, and no
/// line `ConnectionTimeline` joins at 1× crossing two runs, over seeded days of overlapping bursts. The joining rule is
/// restated here from `ConnectionTimeline.overlapping`, over any subset of a subject's bursts, which is what the
/// "talked to" bursts are.
@Suite(.hangCeiling)
struct ActivityRunTests {
    struct Item: Hashable {
        let id: Int
        let who: Int
        let first: Date
        let last: Date
        let talked: Bool
    }

    /// A small generator with a seed, so a failing day can be named and drawn again.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    static func day(seed: UInt64) -> [Item] {
        var random = Seeded(state: seed)
        return (0 ..< 60).map { id in
            let first = Double(Int.random(in: 0 ... 600, using: &random))
            return Item(
                id: id,
                who: Int.random(in: 0 ... 3, using: &random),
                first: Date(timeIntervalSince1970: first),
                last: Date(timeIntervalSince1970: first + Double(Int.random(in: 0 ... 40, using: &random))),
                talked: Bool.random(using: &random)
            )
        }
    }

    static func runs(_ items: [Item]) -> [[Item]] {
        ActivityWording.runs(
            of: items,
            who: \.who,
            first: \.first,
            last: \.last,
            before: { ($0.first, $0.id) < ($1.first, $1.id) }
        )
    }

    /// `ConnectionTimeline.overlapping`, restated: one subject's bursts in runs that overlap in time.
    static func joined(_ items: [Item]) -> [[Item]] {
        var joined: [[Item]] = []
        var end = Date.distantPast
        for item in items.sorted(by: { ($0.first, $0.id) < ($1.first, $1.id) }) {
            if let run = joined.last, let first = run.first, item.who == first.who, item.first <= end {
                joined[joined.count - 1].append(item)
                end = max(end, item.last)
            } else {
                joined.append([item])
                end = item.last
            }
        }
        return joined
    }

    @Test(arguments: (1 ... 200).map(UInt64.init))
    func `every joined line stays inside one run`(seed: UInt64) {
        let items = Self.day(seed: seed)
        let runs = Self.runs(items)
        #expect(runs.flatMap(\.self).sorted { $0.id < $1.id } == items, "every item once")
        #expect(runs.allSatisfy { run in run.allSatisfy { $0.who == run[0].who } }, "one subject a run")
        let runOf = Dictionary(uniqueKeysWithValues: runs.enumerated().flatMap { place, run in
            run.map { ($0.id, place) }
        })
        for who in 0 ... 3 {
            for line in Self.joined(items.filter { $0.who == who && $0.talked }) {
                #expect(Set(line.map { runOf[$0.id] }).count == 1, "seed \(seed)")
            }
        }
    }

    /// The runs are not the whole subject: a burst first seen after the latest activity before it starts a new one.
    @Test func `a quiet stretch starts a new run`() {
        let time = { Date(timeIntervalSince1970: $0) }
        let items = [
            Item(id: 1, who: 0, first: time(0), last: time(10), talked: true),
            Item(id: 2, who: 0, first: time(10), last: time(12), talked: false),
            Item(id: 3, who: 0, first: time(13), last: time(20), talked: true),
            Item(id: 4, who: 1, first: time(5), last: time(30), talked: true),
        ]
        let runs = Self.runs(items).map { $0.map(\.id) }.sorted { $0[0] < $1[0] }
        #expect(runs == [[1, 2], [3], [4]])
    }
}
