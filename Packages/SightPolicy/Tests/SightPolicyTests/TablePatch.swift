// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPolicy
import Testing

/// Where things are in a table's bytes: the format restated by hand, so a test that patches a field says which.
enum Layout {
    static let mark = 0
    static let version = 4
    static let headerLength = 6
    static let totalLength = 8
    static let checksum = 12
    static let generation = 16
    static let knowledgeBaseSequence = 24
    static let knowledgeBaseDigest = 32
    static let registrySequence = 40
    static let registryDigest = 48
    static let mode = 56
    static let agentTimeout = 57
    static let appTimeout = 58
    static let flags = 59
    static let noteFrom = 60
    static let holdFrom = 62
    static let holdTimeout = 64
    static let holdCap = 66
    static let sectionCount = 68
    static let padding = 70
    static let directory = 80
    static let directoryEntry = 12
    static let firstSection = 80 + 15 * 12

    /// The directory entry of a section.
    static func entry(_ section: TableSection) -> Int {
        directory + (Int(section.rawValue) - 1) * directoryEntry
    }
}

/// A table's bytes that a test changes, with the checksum refreshed by a CRC-32 written here apart from the
/// package's, bit by bit from the IEEE definition.
struct Patch {
    var bytes: [UInt8]

    init(_ bytes: [UInt8] = TableFixture.bytes) {
        self.bytes = bytes
    }

    /// Undo the final inversion to continue from a prefix. The empty prefix has CRC zero.
    static func crc32(_ bytes: some Collection<UInt8>, after prefix: UInt32 = 0) -> UInt32 {
        var crc = ~prefix
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0 ..< 8 {
                crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return ~crc
    }

    func u8(_ offset: Int) -> UInt8 {
        bytes[offset]
    }

    func u16(_ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    func u32(_ offset: Int) -> UInt32 {
        (0 ..< 4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << UInt32($1 * 8) }
    }

    mutating func set8(_ offset: Int, _ value: UInt8) {
        bytes[offset] = value
    }

    mutating func set16(_ offset: Int, _ value: UInt16) {
        for index in 0 ..< 2 {
            bytes[offset + index] = UInt8(truncatingIfNeeded: value >> UInt16(index * 8))
        }
    }

    mutating func set32(_ offset: Int, _ value: UInt32) {
        for index in 0 ..< 4 {
            bytes[offset + index] = UInt8(truncatingIfNeeded: value >> UInt32(index * 8))
        }
    }

    mutating func set64(_ offset: Int, _ value: UInt64) {
        for index in 0 ..< 8 {
            bytes[offset + index] = UInt8(truncatingIfNeeded: value >> UInt64(index * 8))
        }
    }

    /// Both fields precede the bytes covered by the CRC. A test walking the bytes may already have it.
    mutating func seal(checksum: UInt32? = nil) {
        set32(Layout.totalLength, UInt32(bytes.count))
        set32(Layout.checksum, checksum ?? Self.crc32(bytes[Layout.generation...]))
    }

    /// Where a section starts and how many records it says it holds.
    func section(_ section: TableSection) -> (offset: Int, count: Int) {
        (Int(u32(Layout.entry(section) + 4)), Int(u32(Layout.entry(section) + 8)))
    }

    /// Where a record starts.
    func record(_ section: TableSection, _ index: Int) -> Int {
        self.section(section).offset + index * section.recordBytes
    }

    /// Swaps two records of a section.
    mutating func swap(_ section: TableSection, _ first: Int, _ second: Int) {
        let size = section.recordBytes
        let one = record(section, first)
        let two = record(section, second)
        let saved = Array(bytes[one ..< one + size])
        bytes.replaceSubrange(one ..< one + size, with: bytes[two ..< two + size])
        bytes.replaceSubrange(two ..< two + size, with: saved)
    }

    /// Copies one record over another.
    mutating func copy(_ section: TableSection, from source: Int, to target: Int) {
        let size = section.recordBytes
        let from = record(section, source)
        let into = record(section, target)
        bytes.replaceSubrange(into ..< into + size, with: Array(bytes[from ..< from + size]))
    }

    /// One string of the pool: where it starts, its kind and its bytes.
    struct PoolString {
        let offset: Int
        let kind: UInt8
        let bytes: [UInt8]
    }

    /// The table's strings, as the pool holds them, with where each starts.
    var strings: [PoolString] {
        let (start, count) = section(.strings)
        var found: [PoolString] = []
        var offset = start
        while offset < start + count {
            let length = Int(bytes[offset + 1])
            found.append(PoolString(
                offset: offset,
                kind: bytes[offset],
                bytes: Array(bytes[offset + 2 ..< offset + 2 + length])
            ))
            offset += 2 + length
        }
        return found
    }

    /// The place of a string in the pool.
    func place(of kind: TableString.Kind, _ text: String) -> Int? {
        let wanted = kind == .name ? TableString.reversedLabels(Array(text.utf8)) : Array(text.utf8)
        return strings.firstIndex { $0.kind == kind.rawValue && $0.bytes == wanted }
    }

    /// The decoder's answer to the fixture's bytes after a change.
    static func refused(_ change: (inout Patch) -> Void) -> TableRefusal? {
        var patch = Patch()
        change(&patch)
        return patch.refusal
    }

    /// The decoder's answer to the fixture's bytes after a change, with the length and checksum made right again.
    static func sealed(_ change: (inout Patch) -> Void) -> TableRefusal? {
        refused { patch in
            change(&patch)
            patch.seal()
        }
    }

    /// The decoder's answer: the refusal, or `nil` if it read the bytes.
    var refusal: TableRefusal? {
        do {
            _ = try TableDecoder.decode(bytes)
            return nil
        } catch {
            return error
        }
    }
}

extension Patch {
    /// Removes one record, moving the later sections back and lowering the section's count, and seals the bytes.
    mutating func remove(_ section: TableSection, record index: Int) {
        let size = section.recordBytes
        let start = record(section, index)
        bytes.removeSubrange(start ..< start + size)
        set32(Layout.entry(section) + 8, UInt32(self.section(section).count - 1))
        for later in TableSection.allCases where later.rawValue > section.rawValue {
            set32(Layout.entry(later) + 4, UInt32(self.section(later).offset - size))
        }
        seal()
    }

    /// Inserts bytes at `offset` inside a section, raising its count by `added`, moving the later sections on, and
    /// seals the bytes.
    mutating func insert(_ run: [UInt8], into section: TableSection, at offset: Int, added: Int) {
        bytes.insert(contentsOf: run, at: offset)
        set32(Layout.entry(section) + 8, UInt32(self.section(section).count + added))
        for later in TableSection.allCases where later.rawValue > section.rawValue {
            set32(Layout.entry(later) + 4, UInt32(self.section(later).offset + run.count))
        }
        seal()
    }

    /// The place of the first scope whose record passes a test.
    func scope(where test: (Int) -> Bool) -> Int? {
        (0 ..< section(.scopes).count).first { test(record(.scopes, $0)) }
    }

    /// The places of one list's entries in each entry section.
    struct ListEntries {
        let names: Range<Int>
        let addresses: Range<Int>
        let groups: Range<Int>
    }

    /// The places, in each entry section, of one list of a scope (0 Never, 1 Always ask, 2 May reach).
    func entries(scope: Int, list: Int) -> ListEntries {
        var starts = [0, 0, 0]
        for index in 0 ... scope {
            for each in 0 ..< 3 {
                let counts = (0 ..< 3).map { Int(u32(record(.scopes, index) + 40 + each * 12 + $0 * 4)) }
                if index == scope, each == list {
                    return ListEntries(
                        names: starts[0] ..< starts[0] + counts[0],
                        addresses: starts[1] ..< starts[1] + counts[1],
                        groups: starts[2] ..< starts[2] + counts[2]
                    )
                }
                starts = zip(starts, counts).map(+)
            }
        }
        return ListEntries(names: 0 ..< 0, addresses: 0 ..< 0, groups: 0 ..< 0)
    }

    /// The place of the first actor of a kind (1 agent, 2 app, 3 macOS).
    func actor(kind: UInt8) -> Int? {
        (0 ..< section(.actors).count).first { u8(record(.actors, $0)) == kind }
    }

    /// The coding agent's scope for its project, which has entries in all three lists.
    var codingScope: Int {
        scope { u8($0 + 6) == PresetKey.codingAgent.tableCode && u8($0 + 4) & 1 == 1 } ?? 0
    }
}
