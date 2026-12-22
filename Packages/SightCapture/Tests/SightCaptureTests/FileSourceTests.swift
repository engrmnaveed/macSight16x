// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import Testing

/// A file is read a piece at a time and gives exactly what its bytes in memory give.
struct FileSourceTests {
    /// A folder of its own under the temporary folder, removed when the body ends.
    static func withTemporaryFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-capture-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    /// Reads every block of an open file, stopping at the first error.
    static func readAll(_ handle: FileHandle, keeping types: Set<UInt32> = []) throws -> ReadOutcome {
        var reader = try PcapngReader(fileHandle: handle, keepingBodiesOf: types)
        var outcome = ReadOutcome()
        do {
            while let block = try reader.next() {
                outcome.blocks.append(block)
            }
        } catch {
            outcome.error = error
        }
        outcome.offset = reader.offset
        outcome.report = reader.report
        return outcome
    }

    /// Packets of many sizes, so that blocks start and end everywhere across the read-ahead buffer's edges, and an
    /// other block several times larger than the buffer.
    static let blocks: [PcapngBlock] = {
        var random = SeededGenerator(state: 7)
        var blocks: [PcapngBlock] = [
            .section(PcapngSection(byteOrder: .bigEndian)),
            .interface(PcapngInterface(linkType: .raw)),
        ]
        for index in 0 ..< 60 {
            let size = random.chance(20) ? random.below(400_000) : random.below(2000)
            let data = (0 ..< size).map { UInt8(truncatingIfNeeded: $0 &+ index) }
            blocks.append(.packet(Fixture.plainPacket(data: data, timestamp: UInt64(index))))
            if index == 30 {
                blocks.append(.other(PcapngOtherBlock(
                    blockType: 0x0000_0BAD,
                    body: PcapngBytes([UInt8](repeating: 9, count: 1_000_000))
                )))
            }
        }
        return blocks
    }()

    @Test func `a file larger than the read-ahead buffer reads as its bytes do`() throws {
        let bytes = try PcapngWriter.bytes(of: Self.blocks)
        #expect(bytes.count > 4 * PcapngLimits.readAheadBytes)
        try Self.withTemporaryFolder { folder in
            let url = folder.appending(path: "large.pcapng")
            try Data(bytes).write(to: url)
            let handle = try FileHandle(forReadingFrom: url)

            let kept = try Self.readAll(handle, keeping: [0x0000_0BAD])
            #expect(kept.error == nil)
            #expect(kept.blocks == Fixture.asRead(Self.blocks, keeping: [0x0000_0BAD]))
            #expect(kept.offset == bytes.count)
            let skipped = try Self.readAll(handle)
            #expect(skipped.blocks == SightCaptureTests.readAll(bytes).blocks)
        }
    }

    @Test func `a cut or damaged file fails as its bytes do`() throws {
        let bytes = try PcapngWriter.bytes(of: Self.blocks)
        // The length of the large other block, in the middle of the file.
        let middle = try PcapngWriter.bytes(of: Self.blocks.prefix(33)).count
        var damaged = bytes
        damaged[middle + 5] ^= 0xFF
        try Self.withTemporaryFolder { folder in
            for (name, content) in [("cut", Array(bytes.prefix(bytes.count - 3))), ("damaged", damaged)] {
                let url = folder.appending(path: "\(name).pcapng")
                try Data(content).write(to: url)
                let fromFile = try Self.readAll(FileHandle(forReadingFrom: url))
                let fromMemory = SightCaptureTests.readAll(content)
                #expect(fromFile == fromMemory, "\(name)")
                #expect(fromFile.error != nil, "\(name)")
            }
        }
    }

    @Test func `two readers of one handle do not share a position`() throws {
        let bytes = try PcapngWriter.bytes(of: Self.blocks)
        try Self.withTemporaryFolder { folder in
            let url = folder.appending(path: "shared.pcapng")
            try Data(bytes).write(to: url)
            let handle = try FileHandle(forReadingFrom: url)
            var first = try PcapngReader(fileHandle: handle)
            var second = try PcapngReader(fileHandle: handle)
            for _ in 0 ..< 10 {
                _ = try first.next()
            }
            var copy = first
            #expect(try second.next() == .section(PcapngSection(byteOrder: .bigEndian)))
            #expect(try first.next() == copy.next())
        }
    }

    @Test func `a folder is not a file the reader opens`() throws {
        try Self.withTemporaryFolder { folder in
            let descriptor = open(folder.path(percentEncoded: false), O_RDONLY)
            try #require(descriptor >= 0)
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            #expect(throws: PcapngReadError.readFailed) { try PcapngReader(fileHandle: handle) }
        }
    }

    @Test func `the file source refuses to read or skip past the end, whatever it is asked`() throws {
        try Self.withTemporaryFolder { folder in
            let url = folder.appending(path: "six.bin")
            try Data([1, 2, 3, 4, 5, 6]).write(to: url)
            var source = try FileSource(handle: FileHandle(forReadingFrom: url))
            var buffer: [UInt8] = []
            #expect(throws: PcapngReadError.truncated) { try source.read(7, appendingTo: &buffer) }
            #expect(throws: PcapngReadError.truncated) { try source.read(-1, appendingTo: &buffer) }
            #expect(throws: PcapngReadError.truncated) { try source.skip(7) }
            #expect(throws: PcapngReadError.truncated) { try source.skip(-1) }
            try source.skip(2)
            try source.read(3, appendingTo: &buffer)
            #expect(buffer == [3, 4, 5])
            #expect(source.remaining == 1)
            #expect(throws: PcapngReadError.truncated) { try source.read(2, appendingTo: &buffer) }
            #expect(throws: PcapngReadError.truncated) { try source.readWord() }
            var words = try FileSource(handle: FileHandle(forReadingFrom: url))
            try words.skip(1)
            #expect(try words.readWord() == 0x0203_0405)
            #expect(words.position == 5)
        }
    }

    /// A marker that fills a secrets block's body, so that any of it left in memory can be found.
    static let marker = Array("NOT-A-REAL-KEY:".utf8) + [0xA5]

    static func secrets(_ copies: Int, length: UInt32? = nil) -> [UInt8] {
        Raw.block(BlockType.decryptionSecrets, Array(repeating: marker, count: copies).flatMap(\.self), length: length)
    }

    static func holdsMarker(_ storage: [UInt8]) -> Bool {
        guard storage.count >= marker.count else { return false }
        return (0 ... storage.count - marker.count).contains { storage[$0 ..< $0 + marker.count].elementsEqual(marker) }
    }

    /// Reads the file at `url` through and gives the read-ahead buffer as it is at the end, and why reading stopped.
    static func storageAfterReading(_ url: URL, keeping types: Set<UInt32>) throws -> ([UInt8], PcapngReadError?) {
        var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url), keepingBodiesOf: types)
        var error: PcapngReadError?
        do {
            while try reader.next() != nil {}
        } catch let caught {
            error = caught
        }
        return try (#require(reader.readAheadStorage), error)
    }

    @Test func `a secrets block's bytes are zeroed in the read buffer as soon as its type is read`() throws {
        // One inside the first read-ahead window, one across its end, and the packets that put it there.
        let before = Raw.headerAndInterface + Self.secrets(8)
        let filler = PcapngLimits.readAheadBytes - before.count - 32 - 100
        let padding = Raw.packet(data: [UInt8](repeating: 0, count: filler - filler % 4))
        let file = before + padding + Self.secrets(512) + Raw.packet(data: [1]) + Self.secrets(4)
        let across = before.count + padding.count
        #expect(across < PcapngLimits.readAheadBytes && across + 12 + 512 * 16 > PcapngLimits.readAheadBytes)
        try Self.withTemporaryFolder { folder in
            let url = folder.appending(path: "secrets.pcapng")
            try Data(file).write(to: url)
            // Asked to keep secrets, the reader still never keeps them.
            let (storage, error) = try Self.storageAfterReading(url, keeping: [BlockType.decryptionSecrets])
            #expect(error == nil)
            #expect(!Self.holdsMarker(storage))
            let read = try Self.readAll(FileHandle(forReadingFrom: url), keeping: [BlockType.decryptionSecrets])
            #expect(read.report.skipped.decryptionSecrets == 3)
            #expect(!read.blocks.contains(where: Self.isKeptSecrets))
        }
    }

    static func isKeptSecrets(_ block: PcapngBlock) -> Bool {
        guard case let .other(other) = block, case .kept = other.content else { return false }
        return other.blockType == BlockType.decryptionSecrets
    }

    @Test func `a secrets block whose length fails its check is zeroed before reading stops`() throws {
        let file = Raw.headerAndInterface + Self.secrets(8, length: 1 << 20)
        try Self.withTemporaryFolder { folder in
            let url = folder.appending(path: "bad-secrets.pcapng")
            try Data(file).write(to: url)
            let (storage, error) = try Self.storageAfterReading(url, keeping: [])
            #expect(error == .lengthPastEnd)
            #expect(!Self.holdsMarker(storage))
        }
    }

    @Test func `an empty file is refused as cut`() throws {
        try Self.withTemporaryFolder { folder in
            let url = folder.appending(path: "empty.pcapng")
            try Data().write(to: url)
            #expect(try Self.readAll(FileHandle(forReadingFrom: url)).error == .truncated)
        }
    }
}
