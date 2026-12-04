// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct DiskIOSourceTests {
    typealias Fixtures = DiskFixtures

    static func snapshot(read: UInt64) -> Result<DriveSnapshot, SampleFailure> {
        .success(DriveSnapshot(drives: [Fixtures.drive("disk0", read: read, written: 0)]))
    }

    static let rate = MetricID(DiskIOMetrics.driveReadRate, instance: DiskFixtures.named("disk0"))

    @Test func `names start with the source's identifier and are unique`() {
        #expect(DiskIOMetrics.source.text == "disk.io")
        #expect(Set(DiskIOMetrics.all).count == DiskIOMetrics.all.count)
        for name in DiskIOMetrics.all {
            #expect(name.text.hasPrefix(DiskIOMetrics.source.text + "."))
            #expect(name.text == name.text.lowercased())
        }
        #expect(Set(DiskIOMetrics.all).isDisjoint(with: DiskSpaceMetrics.all))
    }

    @Test func `the source keeps the previous read, and rates follow the context`() async throws {
        let script = Script([
            Self.snapshot(read: 0), Self.snapshot(read: 100), Self.snapshot(read: 400), Self.snapshot(read: 500),
        ])
        let source = DiskIOSource { () throws(SampleFailure) in try script.next() }

        let first = try await source.sample(context: Fixtures.context(after: nil))
        let second = try await source.sample(context: Fixtures.context(after: 1))
        let afterHole = try await source.sample(context: Fixtures.context(after: 3, isContinuous: false))
        let fourth = try await source.sample(context: Fixtures.context(after: 1))

        #expect(first[Self.rate] == .unknown(.notReported))
        #expect(second[Self.rate] == .known(100))
        #expect(afterHole[Self.rate] == .unknown(.notReported))
        #expect(fourth[Self.rate] == .known(100))
        for readings in [first, second, afterHole, fourth] {
            Fixtures.expectHonest(readings, DiskIOMetrics.coverage)
        }
    }

    @Test func `a failed read is passed on, and the next read compares with the last good one`() async throws {
        let script = Script([Self.snapshot(read: 0), .failure(.readFailed), Self.snapshot(read: 200)])
        let source = DiskIOSource { () throws(SampleFailure) in try script.next() }

        _ = try await source.sample(context: Fixtures.context(after: nil))
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Fixtures.context(after: 1))
        }
        let readings = try await source.sample(context: Fixtures.context(after: 2))
        #expect(readings[Self.rate] == .known(100))
    }

    @Test func `capabilities cover every metric on the standard rule`() async {
        let source = DiskIOSource { () throws(SampleFailure) in DriveSnapshot(drives: [Fixtures.drive("disk0")]) }
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == .standard)
        for name in DiskIOMetrics.all {
            #expect(capabilities.coverage(of: name) == .exact)
        }
    }

    @Test func `with no drive, the source is unavailable because the hardware is absent`() async {
        let source = DiskIOSource { () throws(SampleFailure) in DriveSnapshot(drives: []) }
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
    }

    @Test func `a passing failure when capabilities are asked leaves the source available`() async throws {
        let script = Script([.failure(.readFailed), Self.snapshot(read: 0)])
        let source = DiskIOSource { () throws(SampleFailure) in try script.next() }
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.coverage(of: DiskIOMetrics.readRate) == .exact)
        _ = try await source.sample(context: Fixtures.context(after: nil))
    }

    @Test func `a reader that says its interface is gone makes the source unavailable for that reason`() async {
        let source = DiskIOSource { () throws(SampleFailure) in throw .unavailable(.interfaceMissing) }
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    // MARK: - This Mac

    /// Reads this Mac's drives, trying again if a drive came or went during every walk of one read (a disk image
    /// attached by a build running beside the tests can do that).
    static func sample(_ source: DiskIOSource, after seconds: Int64?) async throws -> MetricReadings {
        for _ in 1 ..< 3 {
            if let readings = try? await source.sample(context: Fixtures.context(after: seconds)) {
                return readings
            }
        }
        return try await source.sample(context: Fixtures.context(after: seconds))
    }

    @Test func `this Mac's drives read as whole, honest numbers`() async throws {
        let source = DiskIOSource()
        let capabilities = await source.capabilities()
        guard capabilities.isAvailable else {
            #expect(capabilities.unavailableReason == .hardwareAbsent)
            return
        }
        let first = try await Self.sample(source, after: nil)
        let second = try await Self.sample(source, after: 1)

        for readings in [first, second] {
            #expect(capabilities.contradictions(in: readings).isEmpty)
            for (metric, reading) in readings {
                if case let .known(value) = reading {
                    #expect(value >= 0 && value.isFinite, "\(metric.name.text)")
                }
            }
            // Every drive in one read has all four of its readings.
            let perDrive = [
                DiskIOMetrics.driveRead, DiskIOMetrics.driveWrite, DiskIOMetrics.driveReadRate,
                DiskIOMetrics.driveWriteRate,
            ]
            for instance in Set(readings.keys.compactMap(\.instance)) {
                #expect(perDrive.allSatisfy { readings[MetricID($0, instance: instance)] != nil })
            }
        }
        // A first read has counters, never rates.
        for (metric, reading) in first where metric.name.text.hasSuffix(".rate") {
            #expect(reading == .unknown(.notReported))
        }
    }
}
