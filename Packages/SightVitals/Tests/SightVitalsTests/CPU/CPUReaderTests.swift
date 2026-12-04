// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Reads this Mac, and asserts only what is true on any Mac: counts, ranges and sums, never exact values.
struct CPUReaderTests {
    @Test func `every core's counters can be read`() throws {
        let cores = try #require(CPUReader.coreTicks())
        #expect(!cores.isEmpty)
        #expect(cores.count <= ProcessInfo.processInfo.processorCount)
    }

    /// A counter can step back a little between two reads (docs/engineering/vitals/cpu.md §3), so this asserts only
    /// that both reads list the same cores.
    @Test func `two reads in a row list the same cores`() throws {
        let first = try #require(CPUReader.coreTicks())
        let second = try #require(CPUReader.coreTicks())
        #expect(first.count == second.count)
    }

    @Test func `the processor's facts are in range`() throws {
        let facts = CPUSource().facts()

        let physical = try #require(Self.value(facts.physicalCores))
        let logical = try #require(Self.value(facts.logicalCores))
        #expect(physical >= 1)
        #expect(logical >= physical)

        switch facts.levels {
        case let .known(levels):
            #expect(!levels.isEmpty)
            #expect(levels.map(\.index) == Array(0 ..< levels.count))
            for level in levels {
                #expect((Self.value(level.physicalCores) ?? 1) >= 1)
                #expect((Self.value(level.logicalCores) ?? 1) >= 1)
            }
            #expect(levels.compactMap { Self.value($0.logicalCores) }.reduce(0, +) <= logical)
        case let .unknown(reason):
            // Where the system reports no levels, the source cannot know them.
            #expect(reason == .notCovered)
        }

        let bootTime = try #require(Self.value(facts.bootTime))
        #expect(bootTime < Date.now)
        #expect(bootTime > Date(timeIntervalSince1970: 1_577_836_800))
    }

    @Test func `the level count agrees with the facts`() {
        let count = CPUReader.levelCount()
        let levels = CPUReader.levels()
        #expect(count.map { _ in true } == levels.map { _ in true })
        if case let .known(count) = count, case let .known(levels) = levels {
            #expect(levels.count == count)
        }
    }

    @Test func `a name the system does not have is not covered`() {
        #expect(CPUReader.integer("hw.perflevel99.physicalcpu") == .unknown(.notCovered))
    }

    @Test func `facts survive coding`() throws {
        let facts = CPUSource().facts()
        #expect(try Coding.throughJSON(facts) == facts)
    }

    static func value<Value>(_ fact: Observed<Value>) -> Value? {
        if case let .known(value) = fact {
            value
        } else {
            nil
        }
    }
}
