// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct MemorySourceTests {
    static let context = SampleContext(
        time: Date(timeIntervalSince1970: 1_800_000_000),
        sincePrevious: nil,
        isContinuous: false
    )

    static func failing() throws(MemoryReadFailure) -> MemorySnapshot {
        throw .vmStatistics(5)
    }

    // MARK: - With fixtures

    @Test func `a source that can read covers every metric exactly, on the standard rule`() async {
        let source = MemorySource(read: { MemoryFixtures.typical }, pressure: { .unknown(.notReported) })
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == .standard)
        #expect(Set(capabilities.coverage.keys) == Set(MemoryMetric.all))
        #expect(capabilities.coverage.values.allSatisfy { $0 == .exact })
    }

    @Test func `a source whose page counts cannot be read is unavailable`() async {
        let source = MemorySource(read: Self.failing, pressure: { .unknown(.notReported) })
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `a failed read is one failed read`() async {
        let source = MemorySource(read: Self.failing, pressure: { .known(.normal) })
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `a read passes the snapshot and the latest pressure level to the formulas`() async throws {
        let source = MemorySource(read: { MemoryFixtures.typical }, pressure: { .known(.warning) })
        let readings = try await source.sample(context: Self.context)
        #expect(readings == MemoryFormulas.readings(from: MemoryFixtures.typical, pressure: .known(.warning)))
        #expect(readings[MetricID(MemoryMetric.pressure)] == .known(1))
    }

    @Test func `the read failure names its call and code for the log`() {
        #expect(MemoryReadFailure.vmStatistics(5).code == 5)
        #expect(MemoryReadFailure.pageSize(4).code == 4)
        #expect(MemoryReadFailure.physicalMemory(22).code == 22)
        #expect(MemoryReadFailure.physicalMemory(22).call.description == "sysctl hw.memsize")
    }

    // MARK: - On this Mac

    // These read the Mac the tests run on, so they check only what holds on any Mac: ranges, relations between
    // figures, and honesty. Never an exact value.

    @Test func `this Mac's memory reads within physical memory, with no contradiction`() async throws {
        let source = MemorySource()
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        let readings = try await source.sample(context: Self.context)
        #expect(Set(readings.keys) == Set(MemoryMetric.all.map { MetricID($0) }))
        #expect(capabilities.contradictions(in: readings).isEmpty)

        guard case let .known(physical) = source.facts().map({ Double($0.physicalMemory) }) else {
            Issue.record("Physical memory was not reported.")
            return
        }
        // Used and every part that is always counted are known and within physical memory.
        for name in [MemoryMetric.used, MemoryMetric.wired, MemoryMetric.compressed, MemoryMetric.cached] {
            guard case let .known(bytes) = readings[MetricID(name)] else {
                Issue.record("\(name.text) was not known.")
                continue
            }
            #expect((0 ... physical).contains(bytes), "\(name.text)")
        }
        // App and free memory are differences of two counts; a value, when there is one, is in range.
        for name in [MemoryMetric.app, MemoryMetric.free] {
            if case let .known(bytes) = readings[MetricID(name)] {
                #expect((0 ... physical).contains(bytes), "\(name.text)")
            }
        }
        if case let .known(share) = readings[MetricID(MemoryMetric.usedShare)] {
            #expect((0 ... 1).contains(share))
        } else {
            Issue.record("The used share was not known.")
        }
        if case let .known(used) = readings[MetricID(MemoryMetric.swapUsed)],
           case let .known(total) = readings[MetricID(MemoryMetric.swapTotal)]
        {
            #expect(used >= 0 && used <= total)
        }
        if case let .known(state) = readings[MetricID(MemoryMetric.pressure)] {
            #expect(MemoryPressure(rawValue: Int(state)) != nil)
        }
    }

    @Test func `this Mac's snapshot holds what the headers promise`() throws {
        let snapshot = try MemoryReader.snapshot()
        #expect(snapshot.pageSize > 0 && snapshot.pageSize & (snapshot.pageSize - 1) == 0, "a power of two")
        #expect(snapshot.physicalMemory > 0)
        // `mach/vm_statistics.h`: speculative pages are already counted in `free_count`.
        #expect(snapshot.pages.speculativeCount <= snapshot.pages.freeCount)
    }

    @Test func `this Mac's facts give its physical memory`() {
        guard case let .known(facts) = MemorySource().facts() else {
            Issue.record("Physical memory was not reported.")
            return
        }
        #expect(facts.physicalMemory > 0)
    }
}
