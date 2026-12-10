// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Measures what grouping costs on a busy stream (plan part 2, "Bounds"): one process opening 10,000 connections a
/// second for 60 s, each ending 50 ms after it starts (two inputs a connection), in calls of 100 ms with a watermark
/// after each. The connections go either all to one destination, or round 10,000 destinations in turn, which opens and
/// closes a burst for nearly every connection, with the limit of 64 open bursts sealing the oldest each time. It is
/// only meaningful in a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=bursts swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightExplain --filter BurstGrouperCostTests
///
/// It prints the time per input over the last 50 s (1,000,500 inputs), and the heap blocks in use after the first 10 s
/// and at the end, which must not grow. Measured on 11 December 2026 on an Apple silicon Mac, release build, the lower
/// of two runs: one destination 975 ns an input, 10,000 destinations 2,313 ns an input (599,500 bursts closed), and
/// the heap blocks in use the same at 60 s as at 10 s in both. At 10,000 connections a second that is 2% and 4.6% of
/// one core; a stream that busy is far past what a person's Mac sees. The budgets below are about twice the figures,
/// for a busier machine.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "bursts"))
struct BurstGrouperCostTests {
    static let perSecond = 10000
    static let seconds = 60
    static let warmUp = 10

    static func heapBlocksInUse() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.blocks_in_use)
    }

    static func id(_ index: Int) -> ConnectionID {
        let value = UInt64(index)
        let bytes = (0 ..< 8).map { UInt8(truncatingIfNeeded: value >> (UInt64(7 - $0) * 8)) }
        return ConnectionID(rawValue: UUID(uuid: (
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            1,
            bytes[0],
            bytes[1],
            bytes[2],
            bytes[3],
            bytes[4],
            bytes[5],
            bytes[6],
            bytes[7]
        )))
    }

    /// The inputs of one call: connections that start in the 100 ms from `start`, those that end in it, and the
    /// watermark at its end.
    static func call(
        _ start: Int,
        subject: Subject,
        destinations: [Destination]
    ) throws -> [BurstGrouper.Input] {
        let span = perSecond / 10
        let duration = perSecond / 20
        var inputs: [BurstGrouper.Input] = []
        inputs.reserveCapacity(2 * span + 1)
        for index in start ..< start + span {
            try inputs.append(.connection(record(index, subject: subject, destinations: destinations, ended: false)))
        }
        for index in max(0, start - duration) ..< start + span - duration {
            try inputs.append(.connection(record(index, subject: subject, destinations: destinations, ended: true)))
        }
        inputs.append(Marks.watermark(Double(start + span) / Double(perSecond) - 0.00001))
        return inputs
    }

    static func record(
        _ index: Int,
        subject: Subject,
        destinations: [Destination],
        ended: Bool
    ) throws -> ConnectionActivity {
        let start = Double(index) / Double(perSecond)
        return try Flow.record(
            id(index),
            subject: subject,
            destination: destinations[index % destinations.count],
            tool: .named(ObservedString("npm")),
            firstSeen: start,
            end: ended ? start + 0.05 : nil
        )
    }

    struct Measure {
        var nanoseconds = 0.0
        var inputs = 0
        var bursts = 0
        var blocksAfterWarmUp = 0
        var blocksAtEnd = 0
    }

    static func run(destinations: [Destination]) throws -> Measure {
        let subject = try Subjects.observed("app-a")
        var grouper = BurstGrouper()
        var measure = Measure()
        let clock = ContinuousClock()
        for second in 0 ..< seconds {
            do {
                let calls = try (0 ..< 10).map { tenth in
                    try call(second * perSecond + tenth * perSecond / 10, subject: subject, destinations: destinations)
                }
                var closed = 0
                let took = clock.measure {
                    for call in calls {
                        closed += grouper.apply(call).count
                    }
                }
                if second >= warmUp {
                    measure.nanoseconds += took / .nanoseconds(1)
                    measure.inputs += calls.reduce(0) { $0 + $1.count }
                }
                measure.bursts += closed
            }
            if second == warmUp - 1 {
                measure.blocksAfterWarmUp = heapBlocksInUse()
            }
        }
        measure.blocksAtEnd = heapBlocksInUse()
        #expect(grouper.index.count <= perSecond / 20 + perSecond / 10)
        return measure
    }

    @Test func `a busy stream costs a few microseconds an input at most, and the heap does not grow`() throws {
        let one = try [Places.service("registry", host: "registry.code.example")]
        let many = try (0 ..< 10000).map { try Places.host("h\($0).code.example") }
        print("Burst grouping: one process, 10,000 connections a second for 60 s, release build")
        print("| Destinations | Time per input | Inputs measured | Bursts closed | Heap blocks after 10 s | At 60 s |")
        print("|---|---|---|---|---|---|")
        for (name, destinations, budget) in [("1", one, 2000.0), ("10,000 in turn", many, 5000.0)] {
            let measure = try Self.run(destinations: destinations)
            let perInput = measure.nanoseconds / Double(measure.inputs)
            print(String(
                format: "| %@ | %.0f ns | %d | %d | %d | %d |",
                name, perInput, measure.inputs, measure.bursts, measure.blocksAfterWarmUp, measure.blocksAtEnd
            ))
            #expect(measure.inputs >= 1_000_000)
            #expect(perInput < budget)
            #expect(measure.blocksAtEnd - measure.blocksAfterWarmUp < 1000)
        }
    }
}
