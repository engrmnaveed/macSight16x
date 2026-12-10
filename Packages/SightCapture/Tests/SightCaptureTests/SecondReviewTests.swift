// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import Synchronization
import Testing

/// The second review's cases (pull request 64), each with the outcome the lead's rulings H1 to H6 give it. Each failed
/// before the second round.
struct SecondReviewTests {
    // MARK: H2, secrets in the read buffer

    /// A secrets block's body: a pattern whose first and last bytes are not zero, so a zeroing that starts late or
    /// stops short leaves a byte to find.
    static func secrets(_ count: Int, length: UInt32? = nil) -> [UInt8] {
        Raw.block(BlockType.decryptionSecrets, [UInt8](repeating: 0xA5, count: count), length: length)
    }

    /// Writes `file`, opens a reader on it, and gives it to `body`.
    static func withReader(_ file: [UInt8], _ body: (inout PcapngReader) throws -> Void) throws {
        try FileSourceTests.withTemporaryFolder { folder in
            let url = folder.appending(path: "secrets.pcapng")
            try Data(file).write(to: url)
            var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
            try body(&reader)
        }
    }

    /// Whether every byte of `range` of the file that the read-ahead window holds is zero.
    static func zeroed(_ range: Range<Int>, in reader: PcapngReader) throws -> Bool {
        let window = try #require(reader.readAheadWindow)
        let held = max(range.lowerBound, window.start) ..< min(range.upperBound, window.start + window.bytes.count)
        return held.allSatisfy { window.bytes[$0 - window.start] == 0 }
    }

    /// Reads to the end or the first refusal.
    static func readToStop(_ reader: inout PcapngReader) -> PcapngReadError? {
        do {
            while try reader.next() != nil {}
            return nil
        } catch {
            return error
        }
    }

    @Test func `a secrets block's body is zeroed byte for byte when its block is read, inside the buffer`() throws {
        let start = Raw.headerAndInterface.count
        let file = Raw.headerAndInterface + Self.secrets(64) + Self.secrets(8) + Raw.packet(data: [1])
        try Self.withReader(file) { reader in
            _ = try reader.next()
            _ = try reader.next()
            _ = try reader.next()
            // The first block's body, every byte of it, and nothing of its closing length.
            #expect(try Self.zeroed(start + 8 ..< start + 8 + 64, in: reader))
            let window = try #require(reader.readAheadWindow)
            #expect(window.bytes[start + 8 + 64 - window.start] == 76)
            _ = try reader.next()
            #expect(try Self.zeroed(start + 76 + 8 ..< start + 76 + 8 + 8, in: reader))
            #expect(Self.readToStop(&reader) == nil)
        }
    }

    @Test func `a secrets block across the buffer's edge, or at the end, is zeroed as far as the buffer holds it`(
    ) throws {
        let filler = PcapngLimits.readAheadBytes - Raw.headerAndInterface.count - 32 - 100
        let padding = Raw.packet(data: [UInt8](repeating: 1, count: filler - filler % 4))
        let start = Raw.headerAndInterface.count + padding.count
        let file = Raw.headerAndInterface + padding + Self.secrets(4000) + Raw.packet(data: [2]) + Self.secrets(12)
        try Self.withReader(file) { reader in
            for _ in 0 ..< 4 {
                _ = try reader.next()
            }
            #expect(try Self.zeroed(start + 8 ..< start + 8 + 4000, in: reader))
            _ = try reader.next()
            _ = try reader.next()
            #expect(try Self.zeroed(file.count - 16 ..< file.count - 4, in: reader))
        }
    }

    /// Files in which reading stops with a secrets block in the buffer.
    static let stopping: [(String, [UInt8])] = {
        let start: [UInt8] = secrets(64) + Raw.headerAndInterface
        let zero: [UInt8] = Raw.headerAndInterface + secrets(64, length: 0)
        let eight: [UInt8] = Raw.headerAndInterface + secrets(64, length: 8)
        let unreadable: [UInt8] = Raw.sectionHeader(major: 2) + secrets(64, length: 0)
        let ahead: [UInt8] = Raw.header + Raw.interface(trailer: 0) + secrets(64)
        // Past the first read-ahead window, so that the last window is short and the first one's bytes are stale.
        let filler = Raw.packet(data: [UInt8](repeating: 0xA5, count: 1000))
        let stale: [UInt8] = Raw.headerAndInterface + (0 ..< 300).flatMap { _ in filler } + Raw.packet(trailer: 0)
        return [
            ("at the very start of the file", start),
            ("with stale bytes of an earlier window", stale),
            ("with a length of 0", zero),
            ("with a length of 8", eight),
            ("after a section of another version", unreadable),
            ("ahead when an earlier block is refused", ahead),
        ]
    }()

    @Test(arguments: stopping)
    func `when reading stops, no byte of a secrets block is left in the buffer`(_: String, file: [UInt8]) throws {
        try Self.withReader(file) { reader in
            #expect(Self.readToStop(&reader) != nil)
            let storage = try #require(reader.readAheadStorage)
            #expect(storage.allSatisfy { $0 == 0 })
        }
    }

    /// A file in which a secrets block's type is read but its length cannot be trusted, and where the block starts.
    struct Untrusted: Sendable, CustomTestStringConvertible {
        let name: String
        let file: [UInt8]
        let start: Int

        init(_ name: String, _ file: [UInt8], _ start: Int) {
            self.name = name
            self.file = file
            self.start = start
        }

        var testDescription: String {
            name
        }
    }

    static let untrusted: [Untrusted] = {
        let start: [UInt8] = secrets(64) + Raw.headerAndInterface
        let big: [UInt8] = Raw.sectionHeader(.bigEndian) + Raw.block(
            BlockType.decryptionSecrets,
            [UInt8](repeating: 0xA5, count: 64),
            .bigEndian,
            length: 0
        )
        let header = Raw.headerAndInterface.count
        return [
            Untrusted("at the very start, little-endian", start, 0),
            Untrusted(
                "at the very start, big-endian",
                Raw.block(BlockType.decryptionSecrets, [UInt8](repeating: 0xA5, count: 64), .bigEndian),
                0
            ),
            Untrusted("with a length of 0", Raw.headerAndInterface + secrets(64, length: 0), header),
            Untrusted("with a length of 8", Raw.headerAndInterface + secrets(64, length: 8), header),
            Untrusted("with a length past the end", Raw.headerAndInterface + secrets(64, length: 1 << 20), header),
            Untrusted("with a length not a multiple of four", Raw.headerAndInterface + secrets(64, length: 70), header),
            Untrusted("big-endian, with a length of 0", big, 28),
        ]
    }()

    @Test(arguments: untrusted)
    func `a secrets block whose length cannot be trusted is zeroed from its start to the end of the buffer`(
        _ case: Untrusted
    ) throws {
        let (file, start) = (`case`.file, `case`.start)
        try Self.withReader(file) { reader in
            // Only the zeroing the block's type starts, not the zeroing when reading stops.
            reader.zeroesBufferOnStop = false
            #expect(Self.readToStop(&reader) != nil)
            let window = try #require(reader.readAheadWindow)
            #expect(try Self.zeroed(start ..< window.start + window.bytes.count, in: reader))
            // Bytes before the block are left alone.
            #expect(window.bytes[0 ..< start - window.start].elementsEqual(file[0 ..< start]))
        }
    }

    @Test func `when reading reaches the end, the whole buffer is zeroed`() throws {
        let file = Raw.headerAndInterface + Raw.packet(data: [UInt8](repeating: 0xA5, count: 100))
        try Self.withReader(file) { reader in
            #expect(Self.readToStop(&reader) == nil)
            let storage = try #require(reader.readAheadStorage)
            #expect(storage.allSatisfy { $0 == 0 })
        }
    }

    @Test func `a secrets block in a section of another version is zeroed when its block is passed over`() throws {
        let start = 28
        let file = Raw.sectionHeader(major: 2) + Self.secrets(64) + Raw.packet(data: [1]) + Raw.headerAndInterface
        try Self.withReader(file) { reader in
            _ = try reader.next()
            _ = try reader.next()
            #expect(try Self.zeroed(start + 8 ..< start + 8 + 64, in: reader))
            #expect(Self.readToStop(&reader) == nil)
        }
    }

    @Test func `when the reader is let go, its read buffer is zeroed`() throws {
        let file = Raw.headerAndInterface + Raw.packet(data: [1]) + Self.secrets(64) + Raw.packet(data: [2])
        let zeroed = Mutex<Bool?>(nil)
        try FileSourceTests.withTemporaryFolder { folder in
            let url = folder.appending(path: "let-go.pcapng")
            try Data(file).write(to: url)
            do {
                var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url), keepingBodiesOf: []) { all in
                    zeroed.withLock { $0 = all }
                }
                // The packet before the secrets block: their bytes are in the buffer, and reading has not stopped.
                _ = try reader.next()
                _ = try reader.next()
                _ = try reader.next()
                #expect(try !Self.zeroed(0 ..< file.count, in: reader))
            }
        }
        #expect(zeroed.withLock { $0 } == true)
    }

    // MARK: H4, the limit of "do not copy"

    @Test func `a block kept without being read is copied whole, do-not-copy options inside it included`() throws {
        let notToCopy = Raw.option(19372, Raw.u32(32473) + Array("x".utf8))
        let statistics = Raw.block(BlockType.interfaceStatistics, Raw.u32(0) + Raw.u64(0) + notToCopy)
        let custom = Raw.block(BlockType.customCopyable, Raw.u32(32473) + notToCopy)
        let file = Raw.headerAndInterface + statistics + custom
        let kept: Set<UInt32> = [BlockType.interfaceStatistics, BlockType.customCopyable]
        let read = readAll(file, keeping: kept)
        let rewritten = try PcapngWriter.bytes(of: read.blocks)

        #expect(read.error == nil)
        // Section, interface, and the two blocks byte for byte.
        #expect(rewritten.suffix(statistics.count + custom.count).elementsEqual(statistics + custom))
    }

    @Test func `a do-not-copy option a caller makes is written, and reads back marked to be left out of rewrites`(
    ) throws {
        let made = PcapngCustomOption(enterpriseNumber: 32473, isCopyable: false, value: .binary([1]))
        let written = try PcapngWriter.bytes(of: [.section(PcapngSection(byteOrder: .littleEndian, custom: [made]))])
        guard case let .section(section) = readAll(written).blocks.first else {
            Issue.record("no section")
            return
        }
        #expect(!made.isLeftOutOfRewrites)
        #expect(section.custom.map(\.isLeftOutOfRewrites) == [true])
    }

    // MARK: H3, a stated section length is never used to skip

    @Test func `a section of another version that states the length of a real section does not hide it`() {
        let real = Raw.headerAndInterface + Raw.packet(data: Array("REAL".utf8))
        let file = Raw.sectionHeader(major: 2, sectionLength: UInt64(real.count)) + real
        let read = readAll(file)

        #expect(read.error == nil)
        #expect(read.blocks.contains {
            if case .packet = $0 {
                true
            } else {
                false
            }
        })
    }

    @Test func `a section header placed inside a packet's data is never read as one`() {
        let inner = Raw.headerAndInterface + Raw.packet(data: Array("ATTACKER".utf8))
        let outer = Raw.headerAndInterface + Raw.packet(data: inner)
        // The stated length lands on the header inside the outer packet's data.
        let landing = UInt64(Raw.headerAndInterface.count + 28)
        let read = readAll(Raw.sectionHeader(major: 2, sectionLength: landing) + outer)
        let packets = read.blocks.compactMap { block -> PcapngPacket? in
            if case let .packet(packet) = block {
                packet
            } else {
                nil
            }
        }

        #expect(read.error == nil)
        #expect(packets.map(\.data.untrusted) == [inner])
    }

    // MARK: H6, the report is exact

    @Test func `a block that crosses a section's stated length is refused and not counted`() {
        let file = Raw.sectionHeader(sectionLength: 12) + Raw.block(0x99, [0, 0, 0, 0])
        let read = readAll(file)

        #expect(read.error == .sectionLengthDisagrees)
        #expect(read.report.skipped.total == 0)
        #expect(read.blocks.count == 1)
    }
}
