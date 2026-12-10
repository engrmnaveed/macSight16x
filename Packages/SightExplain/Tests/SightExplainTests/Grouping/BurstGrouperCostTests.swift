// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Measures what grouping costs on a busy stream (plan part 2, "Bounds"): 10,000 connections a second for 60 s, each
/// ending 50 ms after it starts (two inputs a connection), in calls of 100 ms with a watermark after each. The
/// connections come from one process, either all to one destination, or round 10,000 destinations in turn, which opens
/// and closes a burst for nearly every connection, with the limit of 64 open bursts for the subject sealing its oldest
/// each time; or from 1,000 subjects in turn to the 10,000 destinations, which keeps the limit of 4,096 open bursts in
/// all sealing the oldest of the subject with the most open each time (the lead's ruling W3). It is only meaningful in
/// a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=bursts swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightExplain --filter BurstGrouperCostTests
///
/// It prints the time per input over the last 50 s (1,000,500 inputs), and the heap blocks in use after the first 10 s
/// and at the end, which must not grow. Measured on 11 December 2026 on an Apple silicon Mac, release build, the lowest
/// of four runs taken in turn with the code before the lead's rulings W1 to W7, on a machine other work kept busy (load
/// average 7 to 56 on 15 cores): one destination 1,039 ns an input (981 before), 10,000 destinations 2,468 ns (2,321),
/// 1,000 subjects 3,888 ns (2,679), and the heap blocks in use the same at 60 s as at 10 s in every run. The flood
/// costs more for ranking the subjects, which is a logarithm of them and does not grow with the flood. At 10,000
/// connections a second that is at most 3.9% of one core; a stream that busy is far past what a person's Mac sees. The
/// budgets below are about twice the figures, for a busier machine.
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
        subjects: [Subject],
        destinations: [Destination]
    ) throws -> [BurstGrouper.Input] {
        let span = perSecond / 10
        let duration = perSecond / 20
        var inputs: [BurstGrouper.Input] = []
        inputs.reserveCapacity(2 * span + 1)
        for index in start ..< start + span {
            try inputs.append(.connection(record(index, subjects: subjects, destinations: destinations, ended: false)))
        }
        for index in max(0, start - duration) ..< start + span - duration {
            try inputs.append(.connection(record(index, subjects: subjects, destinations: destinations, ended: true)))
        }
        inputs.append(Marks.watermark(Double(start + span) / Double(perSecond) - 0.00001))
        return inputs
    }

    static func record(
        _ index: Int,
        subjects: [Subject],
        destinations: [Destination],
        ended: Bool
    ) throws -> ConnectionActivity {
        let start = Double(index) / Double(perSecond)
        return try Flow.record(
            id(index),
            subject: subjects[index % subjects.count],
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

    static func run(subjects: [Subject], destinations: [Destination]) throws -> Measure {
        var grouper = BurstGrouper()
        var measure = Measure()
        let clock = ContinuousClock()
        for second in 0 ..< seconds {
            do {
                let calls = try (0 ..< 10).map { tenth in
                    try call(
                        second * perSecond + tenth * perSecond / 10,
                        subjects: subjects,
                        destinations: destinations
                    )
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
        #expect(grouper.open.count <= grouper.configuration.openBursts)
        return measure
    }

    @Test func `a busy stream costs a few microseconds an input at most, and the heap does not grow`() throws {
        let one = try [Places.service("registry", host: "registry.code.example")]
        let many = try (0 ..< 10000).map { try Places.host("h\($0).code.example") }
        let app = try [Subjects.observed("app-a")]
        let flood = try (0 ..< 1000).map { try Subjects.observed("app-\($0)") }
        print("Burst grouping: 10,000 connections a second for 60 s, release build")
        print("| Subjects | Destinations | Time per input | Inputs measured | Bursts closed | Heap blocks after 10 s "
            + "| At 60 s |")
        print("|---|---|---|---|---|---|---|")
        let runs = [
            ("1", app, "1", one, 2000.0),
            ("1", app, "10,000 in turn", many, 5000.0),
            ("1,000 in turn", flood, "10,000 in turn", many, 8000.0),
        ]
        for (who, subjects, name, destinations, budget) in runs {
            let measure = try Self.run(subjects: subjects, destinations: destinations)
            let perInput = measure.nanoseconds / Double(measure.inputs)
            print(String(
                format: "| %@ | %@ | %.0f ns | %d | %d | %d | %d |",
                who, name, perInput, measure.inputs, measure.bursts, measure.blocksAfterWarmUp, measure.blocksAtEnd
            ))
            #expect(measure.inputs >= 1_000_000)
            #expect(perInput < budget)
            #expect(measure.blocksAtEnd - measure.blocksAfterWarmUp < 1000)
        }
    }
}
