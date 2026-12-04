// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures how far each core's ticks over one interval stray: from the interval's length times the tick rate, and
/// from the other cores over the same interval. It reads through the sampler for minutes, so it runs only when asked
/// for:
///
///     SIGHT_MEASURE=cpu-band swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter CPUTickBandTests
///
/// One recording source is watched (read every second) and one is not (every five seconds), both on the live
/// sampler, so the intervals and their lengths are the ones the CPU source gets. `SIGHT_MEASURE_SECONDS` sets the
/// length (240 by default). Start a load of your own first to measure under load. A second test reads back to back
/// for 20 seconds and counts counters that stepped back. The figures in docs/engineering/vitals/cpu.md §3 come from
/// these tests.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "cpu-band"))
struct CPUTickBandTests {
    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 240
    }

    @Test func `ticks per interval through the sampler`() async throws {
        let rate = try #require(Self.tickRate())
        let watched = TickRecorder("watched")
        let background = TickRecorder("background")
        let sampler = VitalsSampler(sources: [watched, background])
        await sampler.setAttention(VitalsAttention(watched: [watched.id]))
        let task = Task { await sampler.run() }
        try await Task.sleep(for: .seconds(Self.seconds))
        task.cancel()
        await task.value

        print("Tick rate \(rate) a second, \(Self.seconds) s")
        print("| Interval | Core intervals | Off elapsed × rate: least, most | Off the median core: least, most |"
            + " Gaps of 4, 6, 8 ticks or more | Outside the band | Steps back |")
        print("|---|---|---|---|---|---|---|")
        for recorder in [watched, background] {
            let intervals = await recorder.intervals
            print(Self.row(recorder.label, intervals: intervals, rate: Double(rate)))
        }
    }

    @Test func `counters read back to back`() throws {
        var previous = try #require(CPUReader.coreTicks())
        var reads = 0
        var stepsBack: [String: Int] = [:]
        var largest: [String: UInt32] = [:]
        let end = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < end {
            guard let current = CPUReader.coreTicks(), current.count == previous.count else { continue }
            reads += 1
            for (old, new) in zip(previous, current) {
                for (state, before, after) in [
                    ("user", old.user, new.user),
                    ("system", old.system, new.system),
                    ("idle", old.idle, new.idle),
                    ("nice", old.nice, new.nice),
                ] where after &- before >= TickDelta.largestStep {
                    stepsBack[state, default: 0] += 1
                    largest[state] = max(largest[state] ?? 0, before &- after)
                }
            }
            previous = current
        }
        print("Back to back, 20 s: \(reads) reads; steps back by state: \(stepsBack), largest: \(largest)")
    }

    // MARK: Helpers

    /// The kernel's tick rate, `hz` in `kern.clockrate` (`sysctl(3)`).
    static func tickRate() -> Int? {
        var info = clockinfo()
        var size = MemoryLayout<clockinfo>.size
        guard sysctlbyname("kern.clockrate", &info, &size, nil, 0) == 0, info.hz > 0 else { return nil }
        return Int(info.hz)
    }

    static func row(_ label: String, intervals: [TickRecorder.Interval], rate: Double) -> String {
        var offElapsed: [Double] = []
        var offMedian: [Double] = []
        var outside = 0
        var stepsBack = 0
        var wide = [0, 0, 0]
        for interval in intervals {
            let sorted = interval.sums.sorted()
            let median = Double(sorted[sorted.count / 2])
            let expected = interval.elapsed * rate
            for sum in interval.sums {
                offElapsed.append(Double(sum) - expected)
                offMedian.append(Double(sum) - median)
                for (index, gap) in [4.0, 6.0, 8.0].enumerated() where abs(Double(sum) - median) >= gap {
                    wide[index] += 1
                }
            }
            outside += interval.outside
            stepsBack += interval.stepsBack
        }
        return String(
            format: "| %@ | %d | %.1f, %.1f | %.0f, %.0f | %d, %d, %d | %d | %d |",
            label,
            offElapsed.count,
            offElapsed.min() ?? .nan,
            offElapsed.max() ?? .nan,
            offMedian.min() ?? .nan,
            offMedian.max() ?? .nan,
            wide[0],
            wide[1],
            wide[2],
            outside,
            stepsBack
        )
    }
}

/// Reads every core's counters on the sampler's schedule and keeps, for each continuous interval, its length and each
/// core's ticks in it. Returns no readings.
actor TickRecorder: MetricSource {
    struct Interval {
        let elapsed: Double
        let sums: [Int64]
        let stepsBack: Int
        /// Cores the CPU source's guard leaves without a figure (`CPUUsage.withoutStrays`), steps back apart.
        let outside: Int
    }

    nonisolated let id: MetricSourceID
    nonisolated let label: String
    private(set) var intervals: [Interval] = []
    private var previous: [CPUTicks]?

    init(_ label: StaticString) {
        id = MetricSourceID(label)
        self.label = "\(label)"
    }

    func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: [:])
    }

    func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        guard let current = CPUReader.coreTicks() else { throw .readFailed }
        defer { previous = current }
        guard let previous, let elapsed = context.continuousElapsed, previous.count == current.count else { return [:] }
        var stepsBack = 0
        let sums = zip(previous, current).map { old, new in
            let steps = [new.user &- old.user, new.system &- old.system, new.idle &- old.idle, new.nice &- old.nice]
                .map { Int64(Int32(bitPattern: $0)) }
            stepsBack += steps.count(where: { $0 < 0 })
            return steps.reduce(0, +)
        }
        let deltas = zip(previous, current).map { TickDelta(from: $0, to: $1) }
        let outside = CPUUsage.withoutStrays(deltas).count(where: { $0 == nil }) - deltas.count(where: { $0 == nil })
        intervals.append(Interval(elapsed: elapsed / .seconds(1), sums: sums, stepsBack: stepsBack, outside: outside))
        return [:]
    }
}
