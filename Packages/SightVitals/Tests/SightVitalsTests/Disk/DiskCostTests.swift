// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measurements behind docs/engineering/vitals/disk.md. They read this Mac for minutes or write gigabytes, so they run
/// only when asked for:
///
///     SIGHT_MEASURE=disk swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter DiskCostTests
///
/// `SIGHT_MEASURE=disk` measures what one read of each kind costs. `SIGHT_MEASURE=disk-write` writes a file of known
/// size into a temporary folder it creates, reads it back, and prints the disk activity source's rates each second,
/// to set beside `iostat -d -w 1` run at the same time; it removes the folder when done. `SIGHT_MEASURE_MEGABYTES`
/// sets the size in MiB (3,000 by default) and `SIGHT_MEASURE_PACE` the MiB written or read per second (300).
/// `SIGHT_MEASURE=offpool` measures the wakeups and memory the off-pool reader adds when reads do not overlap.
/// Nothing is asserted beyond the reads working: the figures are printed.
@Suite(.serialized)
struct DiskCostTests {
    static var measure: String? {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"]
    }

    static func setting(_ name: String, default value: Int) -> Int {
        ProcessInfo.processInfo.environment[name].flatMap(Int.init) ?? value
    }

    @Test(.enabled(if: measure == "disk"))
    func `what one read of each kind costs`() throws {
        print("| Read | Reads | CPU per read | Wall median | Wall 90th percentile | Wall longest |")
        print("|---|---|---|---|---|---|")
        try print(Self.cost("Space, every local volume (sample)", reads: 300) {
            _ = try VolumeReader.read(includingSpace: true)
        })
        try print(Self.cost("Volume facts only (volumes())", reads: 3000) {
            _ = try VolumeReader.read(includingSpace: false)
        })
        try print(Self.cost("Drive statistics, every driver (sample)", reads: 3000) {
            _ = try DriveReader.read()
        })
        let snapshot = try DriveReader.read()
        try print(Self.cost("Drive readings from two snapshots (pure)", reads: 30000) {
            _ = DiskIOReadings.readings(previous: snapshot, current: snapshot, elapsed: .seconds(1))
        })
        let volumes = try VolumeReader.read(includingSpace: true)
        print("Volumes read: \(volumes.volumes.count); drives read: \(snapshot.drives.count)")
    }

    @Test(.enabled(if: measure == "disk"))
    func `space beside df`() throws {
        let snapshot = try VolumeReader.read(includingSpace: true)
        for volume in snapshot.volumes {
            guard let space = volume.space else { continue }
            // In 1024-byte blocks, as `df -k` shows them. Only the startup volume, so no volume name is printed.
            guard volume.isStartup == .known(true) else { continue }
            func blocks(_ value: Int64?) -> String {
                value.map { String($0 / 1024) } ?? "—"
            }
            let used = space.total.flatMap { total in space.free.map { total - $0 } }
            print("Startup volume, 1024-byte blocks: total \(blocks(space.total)), free \(blocks(space.free)), "
                + "available (Finder) \(blocks(space.available)), used \(blocks(used))")
        }
    }

    @Test(.enabled(if: measure == "disk-write"))
    func `rates during a known write and read`() async throws {
        let megabytes = Self.setting("SIGHT_MEASURE_MEGABYTES", default: 3000)
        let pace = Self.setting("SIGHT_MEASURE_PACE", default: 300)
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-disk-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "known-size.bin")

        let source = DiskIOSource()
        let sampler = Task { await Self.printRates(of: source) }
        try await Task.sleep(for: .seconds(3))
        let wrote = try await Self.offPool { try KnownFile.write(file, megabytes: megabytes, pace: pace) }
        print("Wrote \(megabytes) MiB in \(String(format: "%.2f", wrote)) s")
        try await Task.sleep(for: .seconds(3))
        let read = try await Self.offPool { try KnownFile.read(file, pace: pace) }
        print("Read \(megabytes) MiB in \(String(format: "%.2f", read)) s")
        try await Task.sleep(for: .seconds(3))
        sampler.cancel()
        await sampler.value
    }

    @Test(.enabled(if: measure == "offpool"))
    func `what the off-pool reader costs when reads do not overlap`() async throws {
        // Twelve reads two seconds apart, beside the same twelve pauses with no read, at the standard patience.
        let idle = try await Self.wakeups(reads: 12, reading: false)
        let reading = try await Self.wakeups(reads: 12, reading: true)
        print("| Run | Interrupt wakeups | Package idle wakeups |")
        print("|---|---|---|")
        print("| 12 pauses of 2 s, no read | \(idle.interrupt) | \(idle.idle) |")
        print("| 12 pauses of 2 s, one quick read before each | \(reading.interrupt) | \(reading.idle) |")

        // 200,000 quick reads one after another, at a patience of an hour, and the memory still held after them.
        let reader = OffPoolReader(label: "cost", patience: .seconds(3600))
        let before = try Self.footprint()
        for value in 0 ..< 200_000 {
            _ = try await reader.run { () throws(SampleFailure) in value }
        }
        let after = try Self.footprint()
        print("200,000 reads at a patience of an hour: physical footprint grew by "
            + String(format: "%.1f MB", Double(Int64(after) - Int64(before)) / 1_000_000))
    }

    // MARK: - Helpers

    /// This process's wakeups over `reads` pauses of two seconds, with one quick read before each pause or none.
    static func wakeups(reads: Int, reading: Bool) async throws -> (interrupt: UInt64, idle: UInt64) {
        let reader = OffPoolReader(label: "cost")
        let before = try CostRun.Usage.now()
        for value in 0 ..< reads {
            if reading {
                _ = try await reader.run { () throws(SampleFailure) in value }
            }
            try await Task.sleep(for: .seconds(2))
        }
        let after = try CostRun.Usage.now()
        return (after.interruptWakeups - before.interruptWakeups, after.idleWakeups - before.idleWakeups)
    }

    /// This process's physical footprint in bytes, from `proc_pid_rusage`.
    static func footprint() throws -> UInt64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { throw CostRun.Failure.usageUnreadable }
        return info.ri_phys_footprint
    }

    static func cost(_ label: String, reads: Int, _ body: () throws -> Void) throws -> String {
        var walls: [Double] = []
        walls.reserveCapacity(reads)
        let before = try CostRun.Usage.now()
        for _ in 0 ..< reads {
            let start = ContinuousClock.now
            try body()
            walls.append(start.duration(to: .now) / .milliseconds(1))
        }
        let after = try CostRun.Usage.now()
        walls.sort()
        return String(
            format: "| %@ | %d | %.3f ms | %.3f ms | %.3f ms | %.3f ms |",
            label,
            reads,
            (after.cpuSeconds - before.cpuSeconds) * 1000 / Double(reads),
            walls[reads / 2],
            walls[reads * 9 / 10],
            walls[reads - 1]
        )
    }

    /// Prints the time and the rates once a second until cancelled, timing reads as the sampler would.
    static func printRates(of source: DiskIOSource) async {
        var last: ContinuousClock.Instant?
        while !Task.isCancelled {
            let now = ContinuousClock.now
            let context = SampleContext(
                time: .now,
                sincePrevious: last.map { $0.duration(to: now) },
                isContinuous: true
            )
            last = now
            if let readings = try? await source.sample(context: context) {
                func megabytes(_ metric: MetricID) -> String {
                    guard case let .known(value) = readings[metric] else { return "—" }
                    return String(format: "%.1f", value / 1_048_576)
                }
                let drives = readings.keys.filter { $0.name == DiskIOMetrics.driveWriteRate }.compactMap(\.instance)
                let perDrive = drives.map { instance in
                    "\(megabytes(MetricID(DiskIOMetrics.driveReadRate, instance: instance)))/"
                        + "\(megabytes(MetricID(DiskIOMetrics.driveWriteRate, instance: instance)))"
                }
                print(String(format: "%.3f", Date.now.timeIntervalSince1970)
                    + " total read \(megabytes(MetricID(DiskIOMetrics.readRate))) MiB/s"
                    + " write \(megabytes(MetricID(DiskIOMetrics.writeRate))) MiB/s; per drive read/write "
                    + perDrive.joined(separator: " "))
            }
            try? await Task.sleep(until: now.advanced(by: .seconds(1)), clock: .continuous)
        }
    }

    static func offPool<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try work() })
            }
        }
    }
}

/// Writes and reads a file at a steady pace, past the file cache, so the bytes reach the drive when they are counted.
enum KnownFile {
    static let chunk = 4 * 1_048_576

    enum Failure: Error {
        case openFailed, writeFailed, readFailed
    }

    /// Writes `megabytes` MiB of varied bytes, `pace` MiB a second. Returns the seconds it took.
    static func write(_ url: URL, megabytes: Int, pace: Int) throws -> Double {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw Failure.openFailed }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_NOCACHE, 1)
        var generator = SystemRandomNumberGenerator()
        let bytes = (0 ..< chunk).map { _ in UInt8.random(in: 0 ... 255, using: &generator) }
        let chunks = megabytes * 1_048_576 / chunk
        let start = ContinuousClock.now
        for index in 0 ..< chunks {
            let written = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            guard written == chunk else { throw Failure.writeFailed }
            hold(start, done: index + 1, pace: pace)
        }
        guard fsync(descriptor) == 0 else { throw Failure.writeFailed }
        return start.duration(to: .now) / .seconds(1)
    }

    /// Reads the whole file, `pace` MiB a second. Returns the seconds it took.
    static func read(_ url: URL, pace: Int) throws -> Double {
        let descriptor = open(url.path, O_RDONLY)
        guard descriptor >= 0 else { throw Failure.openFailed }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_NOCACHE, 1)
        var buffer = [UInt8](repeating: 0, count: chunk)
        let start = ContinuousClock.now
        var done = 0
        while true {
            let got = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            guard got >= 0 else { throw Failure.readFailed }
            if got == 0 {
                break
            }
            done += 1
            hold(start, done: done, pace: pace)
        }
        return start.duration(to: .now) / .seconds(1)
    }

    /// Waits until `done` chunks are due at `pace` MiB a second.
    private static func hold(_ start: ContinuousClock.Instant, done: Int, pace: Int) {
        let due = Double(done * chunk) / Double(pace * 1_048_576)
        let ahead = due - start.duration(to: .now) / .seconds(1)
        if ahead > 0 {
            usleep(useconds_t(ahead * 1_000_000))
        }
    }
}
