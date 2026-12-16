// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// What the decode cost tests are asked to do, from the environment.
private enum DecodeMeasure {
    static let mode = ProcessInfo.processInfo.environment["SIGHT_MEASURE"]
    /// A folder to keep the tables' bytes in, so that a second run can read one alone.
    static let folder = ProcessInfo.processInfo.environment["SIGHT_MEASURE_DIR"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
    static let file = ProcessInfo.processInfo.environment["SIGHT_MEASURE_FILE"]
}

/// Measures what decoding costs for the two valid tables that cost the decoder most (policy-engine §8.5): the
/// costliest, whose 1 MiB pool holds as many strings as it can, every one referred to, and one of 4 MiB. It is only
/// meaningful in a release build, so it runs only when asked for, in two runs so that the memory run decodes with
/// nothing else before it in its process:
///
///     SIGHT_MEASURE=policy SIGHT_MEASURE_DIR=/path/to/folder swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPolicy --filter TableDecodeCostTests
///     SIGHT_MEASURE=policy-memory SIGHT_MEASURE_DIR=/path/to/folder SIGHT_MEASURE_FILE=costliest.table \
///         swift test -c release -Xswiftc -enable-testing --package-path Packages/SightPolicy \
///         --filter TableDecodeCostTests
///
/// and the second again with `largest.table`. The first compiles both tables, times their decoding, measures the
/// heap a decoded table holds, and reads the pool a million times; the second reads one table's bytes and decodes it
/// once, measured by the process's peak footprint above where it was just before. The results are printed, and the
/// tests fail past the figures docs/engineering/policy-engine.md §8.5 states (`budget`), which come from these tests.
/// Malloc's statistics cover the whole process, so these figures are asserted only here, when asked for.
@Suite(.serialized)
struct TableDecodeCostTests {
    static let costliestName = "costliest.table"
    static let largestName = "largest.table"

    /// The figures policy-engine §8.5 states for each table, in bytes: the most its decoding may take above the
    /// footprint before it, the bytes held, and the most heap a decoded table may hold, in at most 1,000 blocks
    /// whatever its number of strings.
    static func budget(_ name: String) -> (peak: Int, held: Int) {
        name == largestName ? (16_000_000, 8_000_000) : (12_000_000, 6_000_000)
    }

    static let blocksHeld = 1000

    /// The bytes and the blocks of the heap in use now, in every zone.
    static func heapInUse() -> (bytes: Int, blocks: Int) {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return (Int(statistics.size_in_use), Int(statistics.blocks_in_use))
    }

    /// The process's memory footprint now, and the most it has been since the process started, in bytes.
    static func footprint() -> (current: Int, peak: Int) {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return (0, 0) }
        return (Int(info.ri_phys_footprint), Int(info.ri_lifetime_max_phys_footprint))
    }

    /// A key of 1 to 4 bytes for each number, the shortest first, so that the pool holds as many strings as it can.
    static func key(_ number: Int) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789-".utf8)
        var length = 1
        var first = 0
        var size = alphabet.count
        while number - first >= size {
            first += size
            length += 1
            size *= alphabet.count
        }
        var rest = number - first
        var bytes = [UInt8](repeating: 0, count: length)
        for place in (0 ..< length).reversed() {
            bytes[place] = alphabet[rest % alphabet.count]
            rest /= alphabet.count
        }
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }

    /// The costliest valid table, built through the compiler: 437 project scopes of 300 service entries each, the
    /// last cut short, give the most group entries a table holds (131,072), each naming a service key of its own; then
    /// known services, each a key of its own, fill the rest of the 1 MiB pool, the compiler leaving out those past
    /// it. Every string of the pool is referred to, so the counts let it through and every string is read.
    static func costliest() throws -> DecisionTable {
        let groups = TableSection.groupEntries.maximumCount
        let perScope = 300
        var scopes: [Scope] = []
        for start in stride(from: 0, to: groups, by: perScope) {
            let entries = try (start ..< min(start + perScope, groups)).map {
                try ScopeEntry(.service(ServiceKey(key($0))))
            }
            scopes.append(CompileCase.scope(
                scopes.count + 1,
                project: ProjectID(rawValue: Fixture.id(0x10000 + scopes.count)),
                mayReach: entries
            ))
        }
        let known = try Set((groups ..< groups + TableSection.knownNames.maximumCount).map {
            try KnownDestination.service(ServiceKey(key($0)))
        })
        return try TableHistoryTests.compiler.compile(
            CompileCase.policy(scopes: scopes),
            history: DestinationHistory(byActor: [:], onThisMac: known, usualUpload: [:])
        )
    }

    /// A valid table of nearly 4 MiB: 131,000 address entries, 30,000 group entries, and known names that the
    /// compiler leaves out from where the table would pass 4 MiB.
    static func largest() throws -> DecisionTable {
        let addresses = (0 ..< 131_000).map { ScopeEntry(.address(TableHistoryTests.address($0))) }
        let groups = (0 ..< 30000).map { ScopeEntry(.anywhere, ports: PortRange(UInt16($0))) }
        let policy = CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: addresses + groups)])
        let names = Set((0 ..< 20000).map { KnownDestination.name(TableFixture.observed("h\($0).example")) })
        return try TableHistoryTests.compiler.compile(
            policy,
            history: DestinationHistory(byActor: [Fixture.agentActor: names], onThisMac: [], usualUpload: [:])
        )
    }

    static func milliseconds(_ body: () throws -> Void) throws -> Double {
        let clock = ContinuousClock()
        var thrown: (any Error)?
        let took = clock.measure {
            do {
                try body()
            } catch {
                thrown = error
            }
        }
        if let thrown {
            throw thrown
        }
        return took / .milliseconds(1)
    }

    /// Reads a file's bytes straight into one array, so that nothing but the array is held before decoding.
    static func read(_ url: URL) throws -> [UInt8] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try Int(handle.seekToEnd())
        try handle.seek(toOffset: 0)
        let descriptor = handle.fileDescriptor
        return [UInt8](unsafeUninitializedCapacity: size) { buffer, count in
            count = 0
            while count < size {
                let read = Darwin.read(descriptor, buffer.baseAddress.map { $0 + count }, size - count)
                guard read > 0 else { return }
                count += read
            }
        }
    }

    @Test(.enabled(if: DecodeMeasure.mode == "policy"))
    func `decoding the costliest valid table and a table of 4 MiB`() throws {
        for (name, table) in try [(Self.costliestName, Self.costliest()), (Self.largestName, Self.largest())] {
            let bytes = TableEncoder.encode(table)
            if let folder = DecodeMeasure.folder {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data(bytes).write(to: folder.appending(path: name))
            }
            var decodings: [Double] = []
            for _ in 0 ..< 11 {
                try decodings.append(Self.milliseconds { _ = try TableDecoder.decode(bytes) })
            }
            decodings.sort()
            _ = malloc_zone_pressure_relief(nil, 0)
            let before = Self.heapInUse()
            let decoded = try TableDecoder.decode(bytes)
            let held = Self.heapInUse()
            withExtendedLifetime(decoded) {}
            #expect(decoded == table)
            print("\(name): \(bytes.count) bytes; pool \(table.count(.strings)) bytes")
            for section in TableSection.allCases {
                print("  \(section): \(table.count(section))")
            }
            print(String(
                format: "  decode median %.1f ms, fastest %.1f, slowest %.1f",
                decodings[decodings.count / 2],
                decodings[0],
                decodings[decodings.count - 1]
            ))
            print("  heap held by the decoded table: \(held.bytes - before.bytes) bytes", terminator: "")
            print(" in \(held.blocks - before.blocks) blocks")
            #expect(held.bytes - before.bytes <= Self.budget(name).held, "\(name)")
            #expect(held.blocks - before.blocks <= Self.blocksHeld, "\(name)")
        }
    }

    @Test(.enabled(if: DecodeMeasure.mode == "policy"))
    func `a million reads of the pool allocate nothing`() throws {
        let pool = try TableDecoder.decode(TableEncoder.encode(Self.costliest())).pool
        // Every string read is kept, so a read that copied its bytes would leave a block in use for each.
        var kept: [ArraySlice<UInt8>] = []
        kept.reserveCapacity(1_000_000)
        var sum = 0
        let before = Self.heapInUse()
        let took = try Self.milliseconds {
            for read in 0 ..< 1_000_000 {
                let place = read % pool.count
                sum &+= Int(pool.kind(place).rawValue) &+ pool.length(place)
                kept.append(pool.bytes(place))
            }
        }
        let after = Self.heapInUse()
        print(String(format: "A million reads of kind, length and bytes: %.1f ms", took), terminator: "")
        print("; blocks in use after, above before: \(after.blocks - before.blocks) (\(sum) read)")
        #expect(kept.count == 1_000_000)
        #expect(after.blocks - before.blocks < 64)
    }

    /// Run alone, in its own process, on a table the run above kept: reads its bytes, then decodes them once,
    /// measured by the process's peak footprint above the footprint just before the decode, with the bytes held.
    @Test(.enabled(if: DecodeMeasure.mode == "policy-memory" && DecodeMeasure.folder != nil))
    func `the decoder's peak memory, in a fresh process`() throws {
        let folder = try #require(DecodeMeasure.folder)
        let name = DecodeMeasure.file ?? Self.costliestName
        let bytes = try Self.read(folder.appending(path: name))
        _ = malloc_zone_pressure_relief(nil, 0)
        let start = Self.footprint()
        let heap = Self.heapInUse()
        let table = try TableDecoder.decode(bytes)
        let peak = Self.footprint().peak
        let held = Self.heapInUse()
        withExtendedLifetime(table) {}
        print("\(name): \(bytes.count) bytes")
        print("  footprint before decoding, with the bytes: \(start.current); peak before: \(start.peak)")
        print("  peak footprint: \(peak), above the footprint before decoding: \(peak - start.current)")
        print("  heap held by the decoded table: \(held.bytes - heap.bytes) bytes", terminator: "")
        print(" in \(held.blocks - heap.blocks) blocks")
        // The figure is meaningful only if decoding set the process's peak, not anything before it.
        #expect(peak > start.peak, "\(name)")
        #expect(peak - start.current <= Self.budget(name).peak, "\(name)")
        #expect(held.bytes - heap.bytes <= Self.budget(name).held, "\(name)")
        #expect(held.blocks - heap.blocks <= Self.blocksHeld, "\(name)")
    }
}
