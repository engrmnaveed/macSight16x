// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightCapture
import Testing

/// What the cost tests are asked to do, from the environment.
private enum Measure {
    static let mode = ProcessInfo.processInfo.environment["SIGHT_MEASURE"]
    /// A folder to keep the files in, so that a second run can read them alone. Without it they go to a temporary
    /// folder and are removed.
    static let folder = ProcessInfo.processInfo.environment["SIGHT_MEASURE_DIR"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
}

/// Measures what writing and reading a large file costs, and the memory the reader holds. It is only meaningful in a
/// release build, so it runs only when asked for, in two runs so that the memory run reads with nothing else
/// before it in its process:
///
///     SIGHT_MEASURE=pcapng SIGHT_MEASURE_DIR=/path/to/folder swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightCapture --filter PcapngCostTests
///     SIGHT_MEASURE=pcapng-memory SIGHT_MEASURE_DIR=/path/to/folder SIGHT_MEASURE_FILE=largest.pcapng \
///         swift test -c release -Xswiftc -enable-testing --package-path Packages/SightCapture --filter PcapngCostTests
///
/// and the second again with each of the other files named below; §10.1's figures take five such runs a file. The first
/// writes about 1.9 GB. The memory test reads its file once as a fresh process, then ten more times, each read
/// measured on its own, and fails if any passes `PcapngLimits.readerMemoryBytes`. The results are printed; the
/// figures in docs/engineering/architecture.md §10.1 come from these tests.
@Suite(.serialized)
struct PcapngCostTests {
    /// The files: a gigabyte of ordinary packets, and the worst for memory: the largest blocks the reader reads,
    /// blocks full of text that is not UTF-8, and sections with the most interfaces and a packet of the largest size.
    static let ordinaryName = "ordinary.pcapng"
    static let largestName = "largest.pcapng"
    static let interfacesName = "most-interfaces.pcapng"

    /// The time spent encoding blocks, and the time to write the whole file including the disk.
    struct Writing {
        var encoding = Duration.zero
        var total = Duration.zero
    }

    /// What the system has counted for this process, or nil if it does not say.
    private static func usage() -> rusage_info_v4? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info : nil
    }

    /// The process's memory footprint now, and the most it has been since the process started, in bytes.
    static func footprint() -> (current: Int, peak: Int) {
        guard let info = usage() else { return (0, 0) }
        return (Int(info.ri_phys_footprint), Int(info.ri_lifetime_max_phys_footprint))
    }

    /// The instructions the process has completed. Unlike a time, it hardly moves with the load, the core or its
    /// clock. A virtual machine may count none.
    static func instructions() -> UInt64 {
        usage()?.ri_instructions ?? 0
    }

    static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    static func mebibytesPerSecond(_ bytes: Int, _ duration: Duration) -> String {
        String(format: "%.3f s, %.0f MiB/s", seconds(duration), Double(bytes) / 1_048_576 / seconds(duration))
    }

    /// The folder to write to, and whether to remove it afterwards.
    static func withFolder(_ body: (URL) throws -> Void) throws {
        if let folder = Measure.folder {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try body(folder)
            return
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-pcapng-cost-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    /// Writes the packets `make` gives for 0 ..< count to a new file, flushing each 256 KiB or so.
    static func write(
        to url: URL,
        interface: PcapngInterface,
        count: Int,
        make: (Int) -> PcapngPacket
    ) throws -> Writing {
        FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        var writer = PcapngWriter()
        var output: [UInt8] = []
        let clock = ContinuousClock()
        var writing = Writing()
        let start = clock.now
        try writer.write(.section(PcapngSection(byteOrder: .littleEndian)), into: &output)
        try writer.write(.interface(interface), into: &output)
        for index in 0 ..< count {
            let packet = make(index)
            writing.encoding += try clock.measure {
                try writer.write(.packet(packet), into: &output)
            }
            if output.count >= PcapngLimits.readAheadBytes {
                try handle.write(contentsOf: output)
                output.removeAll(keepingCapacity: true)
            }
        }
        try handle.write(contentsOf: output)
        try handle.synchronize()
        writing.total = clock.now - start
        return writing
    }

    /// What reading a file gave: its packets, the time, and the most the heap grew while a block was held.
    struct Reading {
        var packets = 0
        var took = Duration.zero
        var heapGrowth = 0
    }

    /// Reads the file for the time alone, then again sampling the heap every `every` blocks while the block is held.
    static func read(_ url: URL, sampling every: Int) throws -> Reading {
        var reading = Reading()
        let start = ContinuousClock.now
        var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
        while let block = try reader.next() {
            if case .packet = block {
                reading.packets += 1
            }
        }
        reading.took = ContinuousClock.now - start

        let before = heapInUse()
        var sampled = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
        var index = 0
        while let block = try sampled.next() {
            if index.isMultiple(of: every) {
                reading.heapGrowth = max(reading.heapGrowth, heapInUse() - before)
            }
            index += 1
            withExtendedLifetime(block) {}
        }
        return reading
    }

    @Test(.enabled(if: Measure.mode == "pcapng"))
    func `writing and reading a gigabyte of ordinary packets`() throws {
        try Self.withFolder { folder in
            let url = folder.appending(path: Self.ordinaryName)
            let count = 1_048_576
            let data = PcapngBytes((0 ..< 1000).map { UInt8(truncatingIfNeeded: $0) })
            let interface = PcapngInterface(linkType: .ethernet, snapLength: 65535, timestampResolution: .nanoseconds)

            let writing = try Self.write(to: url, interface: interface, count: count) { index in
                PcapngPacket(
                    interfaceID: 0,
                    timestamp: 1_796_000_000_000_000_000 + UInt64(index) * 1000,
                    originalLength: 1000,
                    data: data,
                    flags: PcapngPacketFlags(direction: index.isMultiple(of: 2) ? .outbound : .inbound),
                    processes: [PcapngPacket.ProcessThread(processID: 4242, threadID: 0)]
                )
            }
            let reading = try Self.read(url, sampling: 64)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
            let size = try #require(attributes[.size] as? Int)
            print("\(count) packets of 1,000 bytes with flags and a process, \(size) bytes")
            print("  encode \(Self.mebibytesPerSecond(size, writing.encoding))")
            print("  write with the disk \(Self.mebibytesPerSecond(size, writing.total))")
            print("  read \(Self.mebibytesPerSecond(size, reading.took))")
            print("  heap above where it was, holding a block, every 64th: at most \(reading.heapGrowth) bytes")

            #expect(reading.packets == count)
            #expect(reading.heapGrowth < PcapngLimits.readerMemoryBytes)
        }
    }

    @Test(.enabled(if: Measure.mode == "pcapng"))
    func `writing and reading the largest blocks the reader reads`() throws {
        try Self.withFolder { folder in
            let url = folder.appending(path: Self.largestName)
            let count = 256
            let size = PcapngLimits.blockBytes - BlockType.packetMinimumBytes
            let data = PcapngBytes((0 ..< size).map { UInt8(truncatingIfNeeded: $0) })

            let writing = try Self.write(to: url, interface: PcapngInterface(linkType: .raw), count: count) { index in
                PcapngPacket(interfaceID: 0, timestamp: UInt64(index), originalLength: UInt32(size), data: data)
            }
            let reading = try Self.read(url, sampling: 1)
            let bytes = count * PcapngLimits.blockBytes
            print("\(count) packets of \(size) bytes, the largest a block holds, \(bytes + 48) bytes")
            print("  encode \(Self.mebibytesPerSecond(bytes, writing.encoding))")
            print("  write with the disk \(Self.mebibytesPerSecond(bytes, writing.total))")
            print("  read \(Self.mebibytesPerSecond(bytes, reading.took))")
            print("  heap above where it was, holding each block: at most \(reading.heapGrowth) bytes")

            #expect(reading.packets == count)
            #expect(reading.heapGrowth < PcapngLimits.readerMemoryBytes)
        }
    }

    /// The review's kind of file: blocks of about 1 MiB that hold 512 comments of 2,040 bytes that are not UTF-8.
    static let hostileName = "hostile-text.pcapng"

    @Test(.enabled(if: Measure.mode == "pcapng"))
    func `reading blocks full of text that is not UTF-8`() throws {
        try Self.withFolder { folder in
            let url = folder.appending(path: Self.hostileName)
            let count = 256
            let comment = Raw.option(1, [UInt8](repeating: 0xFF, count: 2040))
            let packet = Raw.packet(options: (0 ..< PcapngLimits.optionsPerBlock).flatMap { _ in comment })
            FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            try handle.write(contentsOf: Raw.headerAndInterface)
            for _ in 0 ..< count {
                try handle.write(contentsOf: packet)
            }
            try handle.close()

            let reading = try Self.read(url, sampling: 1)
            let bytes = Raw.headerAndInterface.count + count * packet.count
            print("\(count) packets of \(PcapngLimits.optionsPerBlock) comments of 0xFF bytes, \(bytes) bytes")
            print("  read \(Self.mebibytesPerSecond(bytes, reading.took))")
            print("  heap above where it was, holding each block: at most \(reading.heapGrowth) bytes")

            #expect(reading.packets == count)
            #expect(reading.heapGrowth < PcapngLimits.readerMemoryBytes)
        }
    }

    @Test(.enabled(if: Measure.mode == "pcapng"))
    func `reading sections of the most interfaces`() throws {
        try Self.withFolder { folder in
            let url = folder.appending(path: Self.interfacesName)
            let name = Raw.option(2, [UInt8](repeating: 0x61, count: 200))
            let section = Raw.header + (0 ..< PcapngLimits.interfacesPerSection)
                .flatMap { _ in Raw.interface(options: name) }
            let packet = Raw.packet(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 32))
            FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            for _ in 0 ..< 16 {
                try handle.write(contentsOf: section + packet)
            }
            try handle.close()

            let reading = try Self.read(url, sampling: 1)
            let bytes = 16 * (section.count + packet.count)
            print("16 sections of \(PcapngLimits.interfacesPerSection) interfaces and a largest packet, \(bytes) bytes")
            print("  read \(Self.mebibytesPerSecond(bytes, reading.took))")
            #expect(reading.packets == 16)
        }
    }

    /// The smallest blocks there are: a type the reader skips, with no body, twelve bytes each. What each block costs
    /// apart from its bytes shows here and nowhere else.
    @Test(.enabled(if: Measure.mode == "pcapng"))
    func `reading the smallest blocks`() throws {
        try Self.withFolder { folder in
            let url = folder.appending(path: "smallest.pcapng")
            let count = 8_388_608
            let block = Raw.block(0x0000_0005, [])
            let piece = [UInt8]((0 ..< 65536).map { _ in block }.joined())
            FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            try handle.write(contentsOf: Raw.headerAndInterface)
            for _ in 0 ..< count / 65536 {
                try handle.write(contentsOf: piece)
            }
            try handle.close()

            var took: [Double] = []
            var instructions: [Double] = []
            for _ in 0 ..< 5 {
                var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
                let before = Self.instructions()
                try took.append(Self.seconds(processorTime { while try reader.next() != nil {} }))
                instructions.append(Double(Self.instructions() - before) / Double(count))
                #expect(reader.report.skipped.total == count)
            }
            print("\(count) blocks of \(block.count) bytes, skipped")
            print("  read, processor time of five reads: \(took.map { String(format: "%.3f s", $0) })")
            print("  instructions for each block: \(instructions.map { String(format: "%.1f", $0) })")
        }
    }

    /// Run alone, in its own process, on a file the runs above kept. First the reader reads the file once, measured by
    /// the process's peak footprint above where it started, as a fresh process sees it. Then it reads the file ten
    /// times, each read measured on its own: the footprint after every block, while the block is held, above the
    /// footprint just before that read, with the memory the allocator kept from the read before given back first.
    /// The test fails if any of these passes `PcapngLimits.readerMemoryBytes`.
    @Test(.enabled(if: Measure.mode == "pcapng-memory" && Measure.folder != nil))
    func `the reader's peak memory`() throws {
        let folder = try #require(Measure.folder)
        // One file a run gives each its own process; with none named, each is read in turn.
        let named = ProcessInfo.processInfo.environment["SIGHT_MEASURE_FILE"]
        let names = [Self.ordinaryName, Self.largestName, Self.hostileName, Self.interfacesName]
        for name in named.map({ [$0] }) ?? names {
            let url = folder.appending(path: name)
            let start = Self.footprint()
            var first = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
            while try first.next() != nil {}
            let once = Self.footprint().peak - start.current
            var peaks: [Int] = []
            for _ in 0 ..< 10 {
                _ = malloc_zone_pressure_relief(nil, 0)
                let before = Self.footprint().current
                var peak = 0
                var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
                while let block = try reader.next() {
                    peak = max(peak, Self.footprint().current - before)
                    withExtendedLifetime(block) {}
                }
                peaks.append(peak)
            }
            print("\(name): one read in a fresh process, peak footprint above where it started: \(once)")
            print("\(name): each read's peak footprint above the footprint before it: \(peaks)")
            #expect(once <= PcapngLimits.readerMemoryBytes, "\(name)")
            #expect(peaks.allSatisfy { $0 <= PcapngLimits.readerMemoryBytes }, "\(name)")
        }
    }
}
