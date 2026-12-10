// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPolicy
import Testing

/// The encoded form, field by field against the format as policy-engine §8.1 states it, encode-then-decode as the
/// identity, and the golden file that fixes format version 1 byte for byte.
@Suite("Table encoder")
struct TableEncoderTests {
    @Test func `the header holds the format's fields where the format puts them`() {
        let patch = Patch()
        let header = TableFixture.table.header
        #expect(Array(patch.bytes[0 ..< 4]) == Array("SGDT".utf8))
        #expect(patch.u16(Layout.version) == 1)
        #expect(patch.u16(Layout.headerLength) == 80)
        #expect(Int(patch.u32(Layout.totalLength)) == patch.bytes.count)
        #expect(patch.u32(Layout.checksum) == Patch.crc32(patch.bytes[16...]))
        #expect(patch.u32(Layout.generation) == 42 && patch.u32(Layout.generation + 4) == 0)
        #expect(patch.u32(Layout.knowledgeBaseSequence) == 3 && patch.u32(Layout.knowledgeBaseSequence + 4) == 0)
        #expect(Array(patch.bytes[Layout.knowledgeBaseDigest ..< Layout.knowledgeBaseDigest + 8])
            == Array(1 ... 8))
        #expect(patch.u32(Layout.registrySequence) == 7 && patch.u32(Layout.registrySequence + 4) == 0)
        #expect(Array(patch.bytes[Layout.registryDigest ..< Layout.registryDigest + 8]) == Array(101 ... 108))
        #expect(patch.u8(Layout.mode) == 2)
        #expect(patch.u8(Layout.agentTimeout) == 2 && patch.u8(Layout.appTimeout) == 1)
        #expect(patch.u8(Layout.flags) == 0)
        #expect(patch.u16(Layout.noteFrom) == 3 && patch.u16(Layout.holdFrom) == 6)
        #expect(patch.u16(Layout.holdTimeout) == 30 && patch.u16(Layout.holdCap) == 60)
        #expect(patch.u16(Layout.sectionCount) == 15)
        #expect(patch.bytes[Layout.padding ..< Layout.directory].allSatisfy { $0 == 0 })
        #expect(Layout.directory - Layout.padding == 10)
        #expect(header.version == 1 && header.generation == 42 && header.mode == .guard)
        #expect(header.knowledgeBase == TableFixture.identity && header.registry == TableFixture.registryIdentity)
    }

    @Test func `the directory lists every section once, in order, with no gap, ending at the end`() {
        let patch = Patch()
        var expected = Layout.firstSection
        for section in TableSection.allCases {
            let entry = Layout.entry(section)
            #expect(patch.u16(entry) == section.rawValue)
            #expect(Int(patch.u16(entry + 2)) == section.recordBytes)
            #expect(Int(patch.u32(entry + 4)) == expected, "\(section)")
            #expect(Int(patch.u32(entry + 8)) == TableFixture.table.count(section), "\(section)")
            expected += TableFixture.table.count(section) * section.recordBytes
        }
        #expect(expected == patch.bytes.count)
        #expect(TableFixture.table.encodedByteCount == patch.bytes.count)
        // The fixture fills every section, so every record kind is in the golden file.
        for section in TableSection.allCases {
            #expect(TableFixture.table.count(section) > 0, "\(section)")
        }
    }

    @Test func `the header's flags say all agents are paused and the suffix list was not known`() throws {
        #expect(TableHeader.knownFlags == 0x0F)
        var policy = TableFixture.policy
        policy.paused.allAgents = true
        let compiler = PolicyCompiler(
            registry: TableFixture.registry,
            classes: TableFixture.classes,
            suffixes: .notRead
        )
        let table = try compiler.compile(policy)
        let patch = Patch(TableEncoder.encode(table))
        #expect(patch.u8(Layout.flags) == 3)
        #expect(table.header.allAgentsPaused && table.header.suffixListNotKnown)
        #expect(try TableDecoder.decode(patch.bytes) == table)
    }

    @Test func `encoding then decoding gives the same table, for random policies`() throws {
        let run = FuzzRun(defaultCount: 200)
        for seed in run.seeds {
            let table = try RandomInputs(seed: seed).compile()
            let bytes = TableEncoder.encode(table)
            #expect(bytes.count == table.encodedByteCount, "seed \(seed)")
            let decoded = try TableDecoder.decode(bytes)
            #expect(decoded == table, "seed \(seed)")
            #expect(TableEncoder.encode(decoded) == bytes, "seed \(seed)")
        }
    }

    /// `Tests/Fixtures/decision-table-v1.hex`: the fixture policy's table, 32 bytes to a line in hexadecimal. It
    /// fixes format version 1: any change to the bytes the compiler writes fails here, in every process, whatever its
    /// hash seed. To write it again after a change the lead has ruled a new version, run the test with
    /// `SIGHT_GOLDEN=write`.
    static let goldenURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightPolicyTests
        .deletingLastPathComponent() // Tests
        .appending(path: "Fixtures/decision-table-v1.hex")

    static func hex(_ bytes: [UInt8]) -> String {
        stride(from: 0, to: bytes.count, by: 32).map { start in
            bytes[start ..< min(start + 32, bytes.count)].map { String(format: "%02x", $0) }.joined()
        }.joined(separator: "\n") + "\n"
    }

    static func bytes(hex text: String) -> [UInt8]? {
        let digits = Array(text.utf8.filter { $0 != UInt8(ascii: "\n") })
        guard digits.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let pair = String(bytes: digits[index ..< index + 2], encoding: .ascii), let byte = UInt8(
                pair,
                radix: 16
            )
            else {
                return nil
            }
            bytes.append(byte)
        }
        return bytes
    }

    @Test func `the fixture policy compiles to the golden file, byte for byte`() throws {
        if ProcessInfo.processInfo.environment["SIGHT_GOLDEN"] == "write" {
            try Self.hex(TableFixture.bytes).write(to: Self.goldenURL, atomically: true, encoding: .utf8)
        }
        let text = try String(contentsOf: Self.goldenURL, encoding: .utf8)
        let golden = try #require(Self.bytes(hex: text))
        #expect(golden == TableFixture.bytes)
        #expect(try TableDecoder.decode(golden) == TableFixture.table)
    }
}
