// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Every refusal of the decoder, each from the fixture table's bytes with one thing changed and the checksum made
/// right again, so that the rule under test is the one that refuses.
@Suite("Table decoder: refusals")
struct TableDecoderTests {
    @Test func `the fixture table is read, and reads as itself`() throws {
        let table = try TableDecoder.decode(TableFixture.bytes)
        #expect(table == TableFixture.table)
        #expect(TableEncoder.encode(table) == TableFixture.bytes)
    }

    // MARK: Size and header

    @Test func `more than 4 MiB is refused before anything is read, and 4 MiB is not refused for its size`() {
        #expect(Patch([UInt8](repeating: 0, count: TableLimits.totalBytes + 1)).refusal == .tooLarge)
        #expect(Patch([UInt8](repeating: 0xFF, count: TableLimits.totalBytes + 1)).refusal == .tooLarge)
        #expect(Patch([UInt8](repeating: 0, count: TableLimits.totalBytes)).refusal == .notATable)
    }

    @Test func `fewer bytes than the header, or than the header and the directory, are refused`() {
        #expect(Patch([]).refusal == .truncated)
        #expect(Patch(Array(TableFixture.bytes.prefix(63))).refusal == .truncated)
        var short = Patch(Array(TableFixture.bytes.prefix(Layout.firstSection - 1)))
        short.seal()
        #expect(short.refusal == .truncated)
    }

    @Test func `the mark is checked`() {
        #expect(Patch.sealed { $0.set8(Layout.mark + 3, UInt8(ascii: "X")) } == .notATable)
    }

    @Test func `a newer, an older and a zero version are refused`() {
        #expect(Patch.sealed { $0.set16(Layout.version, 2) } == .newerVersion)
        #expect(Patch.sealed { $0.set16(Layout.version, 0xFFFF) } == .newerVersion)
        #expect(Patch.sealed { $0.set16(Layout.version, 0) } == .versionNotSupported)
    }

    @Test func `the header's length must be 64`() {
        #expect(Patch.sealed { $0.set16(Layout.headerLength, 65) } == .headerLengthWrong)
        #expect(Patch.sealed { $0.set16(Layout.headerLength, 0) } == .headerLengthWrong)
    }

    @Test func `the total length must be the number of bytes`() {
        #expect(Patch.refused { $0.set32(Layout.totalLength, UInt32($0.bytes.count + 1)) } == .totalLengthWrong)
        #expect(Patch.refused { $0.set32(Layout.totalLength, UInt32($0.bytes.count - 1)) } == .totalLengthWrong)
    }

    @Test func `a changed byte after the checksum field fails the checksum`() {
        #expect(Patch.refused { $0.bytes[$0.bytes.count - 1] ^= 1 } == .checksumMismatch)
        #expect(Patch.refused { $0.bytes[Layout.generation] ^= 0x80 } == .checksumMismatch)
        #expect(Patch.refused { $0.bytes[Layout.checksum] ^= 1 } == .checksumMismatch)
    }

    @Test func `the header must list this version's sections`() {
        #expect(Patch.sealed { $0.set16(Layout.sectionCount, 14) } == .sectionCountWrong)
        #expect(Patch.sealed { $0.set16(Layout.sectionCount, 16) } == .sectionCountWrong)
    }

    @Test func `an unknown mode, timeout verdict or header flag is refused`() {
        #expect(Patch.sealed { $0.set8(Layout.mode, 0) } == .headerValueUnknown)
        #expect(Patch.sealed { $0.set8(Layout.mode, 4) } == .headerValueUnknown)
        #expect(Patch.sealed { $0.set8(Layout.agentTimeout, 3) } == .headerValueUnknown)
        #expect(Patch.sealed { $0.set8(Layout.appTimeout, 0) } == .headerValueUnknown)
        #expect(Patch.sealed { $0.set8(Layout.flags, 0x20) } == .headerValueUnknown)
        #expect(Patch.sealed { $0.set8(Layout.flags, 0x80) } == .headerValueUnknown)
    }

    @Test func `a byte the header leaves unused must be zero`() {
        for offset in Layout.padding ..< Layout.directory {
            #expect(Patch.sealed { $0.set8(offset, 1) } == .headerPaddingNotZero, "byte \(offset)")
        }
    }

    @Test func `thresholds and hold times are checked as PolicySettings checks them`() {
        #expect(Patch.sealed { $0.set16(Layout.noteFrom, 7) } == .settingsNotValid)
        #expect(Patch.sealed { $0.set16(Layout.noteFrom, 0) } == .settingsNotValid)
        #expect(Patch.sealed { $0.set16(Layout.holdFrom, 23) } == .settingsNotValid)
        #expect(Patch.sealed { $0.set16(Layout.holdFrom, 22) } == nil)
        #expect(Patch.sealed { $0.set16(Layout.holdTimeout, 0) } == .settingsNotValid)
        #expect(Patch.sealed { $0.set16(Layout.holdCap, 0) } == .settingsNotValid)
        #expect(Patch.sealed { $0.set16(Layout.holdTimeout, 61) } == .settingsNotValid)
    }

    // MARK: Directory

    @Test func `a section missing, repeated, unknown or out of order is refused`() {
        #expect(Patch.sealed { $0.set16(Layout.entry(.actors), TableSection.services.rawValue) }
            == .sectionOutOfOrder(.actors))
        #expect(Patch.sealed { $0.set16(Layout.entry(.services), TableSection.actors.rawValue) }
            == .sectionOutOfOrder(.services))
        #expect(Patch.sealed { $0.set16(Layout.entry(.paused), 99) } == .sectionOutOfOrder(.paused))
        #expect(Patch.sealed { $0.set16(Layout.entry(.strings), 0) } == .sectionOutOfOrder(.strings))
    }

    @Test func `a record size other than this version's is refused`() {
        #expect(Patch.sealed { $0.set16(Layout.entry(.actors) + 2, 13) } == .recordSizeWrong(.actors))
        #expect(Patch.sealed { $0.set16(Layout.entry(.strings) + 2, 0) } == .recordSizeWrong(.strings))
    }

    @Test func `a gap or an overlap between sections is refused`() {
        #expect(Patch.sealed { $0.set32(Layout.entry(.actors) + 4, $0.u32(Layout.entry(.actors) + 4) + 1) }
            == .sectionNotContiguous(.actors))
        #expect(Patch.sealed { $0.set32(Layout.entry(.strings) + 4, UInt32(Layout.firstSection - 1)) }
            == .sectionNotContiguous(.strings))
        // One more actor than there is room for overlaps the next section.
        #expect(Patch.sealed { $0.set32(Layout.entry(.actors) + 8, $0.u32(Layout.entry(.actors) + 8) + 1) }
            == .sectionNotContiguous(.services))
    }

    @Test func `a count over its cap is refused before anything is allocated for it, 2^32 - 1 included`() {
        for section in TableSection.allCases {
            #expect(
                Patch.sealed { $0.set32(Layout.entry(section) + 8, UInt32(section.maximumCount + 1)) }
                    == .tooManyRecords(section),
                "\(section)"
            )
            #expect(
                Patch.sealed { $0.set32(Layout.entry(section) + 8, UInt32.max) } == .tooManyRecords(section),
                "\(section)"
            )
            #expect(
                Patch.sealed { $0.set32(Layout.entry(section) + 8, 1 << 31) } == .tooManyRecords(section),
                "\(section)"
            )
        }
    }

    @Test func `a section that runs past the end is refused, with offsets near the top of the arithmetic`() {
        #expect(Patch.sealed { $0.set32(Layout.entry(.paused) + 8, $0.u32(Layout.entry(.paused) + 8) + 1) }
            == .sectionPastEnd(.paused))
        #expect(Patch.sealed { patch in
            patch.set32(Layout.entry(.paused) + 4, UInt32.max)
        } == .sectionNotContiguous(.paused))
    }

    @Test func `bytes after the last section are refused`() {
        #expect(Patch.sealed { $0.bytes += [0, 0, 0, 0] } == .bytesAfterSections)
    }

    // MARK: Strings

    @Test func `a string that breaks its kind's rule is refused`() throws {
        let strings = Patch().strings
        let name = try #require(strings.firstIndex { $0.kind == TableString.Kind.name.rawValue })
        let key = try #require(strings.firstIndex { $0.kind == TableString.Kind.agentKey.rawValue })
        let team = try #require(strings.firstIndex { $0.kind == TableString.Kind.team.rawValue })
        // A capital in a name, a byte no name allows, an underscore in a key, a lower-case team, an unknown kind.
        #expect(Patch.sealed { $0.set8(strings[name].offset + 2, UInt8(ascii: "E")) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(strings[name].offset + 2, UInt8(ascii: "*")) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(strings[name].offset + 2, 0xC3) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(strings[key].offset + 3, UInt8(ascii: "_")) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(strings[team].offset + 2, UInt8(ascii: "e")) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(strings[name].offset, 9) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(strings[name].offset, 0) } == .stringNotValid)
    }

    @Test func `a string cut by the end of the pool, or of no bytes, is refused`() throws {
        let strings = Patch().strings
        let last = try #require(strings.last)
        #expect(Patch.sealed { $0.set8(last.offset + 1, UInt8(last.bytes.count + 1)) } == .stringNotValid)
        #expect(Patch.sealed { $0.set8(last.offset + 1, 0xFF) } == .stringNotValid)
        // Even when the bytes past the pool would pass the string's rule: the last string is a key, and the next
        // section starts with two letters.
        try #require(last.kind == TableString.Kind.serviceKey.rawValue)
        #expect(Patch.sealed { patch in
            patch.set8(last.offset + 1, UInt8(last.bytes.count + 2))
            let next = patch.section(.actors).offset
            patch.set8(next, UInt8(ascii: "a"))
            patch.set8(next + 1, UInt8(ascii: "a"))
        } == .stringNotValid)
        let first = try #require(strings.first)
        #expect(Patch.sealed { $0.set8(first.offset + 1, 0) } == .stringNotValid)
    }

    @Test func `strings out of order, or one string twice, are refused`() throws {
        let strings = Patch().strings
        // Two neighbouring strings of one kind and one length, swapped.
        let pair = try #require((1 ..< strings.count).first {
            strings[$0].kind == strings[$0 - 1].kind && strings[$0].bytes.count == strings[$0 - 1].bytes.count
        })
        #expect(Patch.sealed { patch in
            let size = strings[pair].bytes.count
            patch.bytes.replaceSubrange(
                strings[pair - 1].offset + 2 ..< strings[pair - 1].offset + 2 + size,
                with: strings[pair].bytes
            )
            patch.bytes.replaceSubrange(
                strings[pair].offset + 2 ..< strings[pair].offset + 2 + size,
                with: strings[pair - 1].bytes
            )
        } == .recordsOutOfOrder(.strings))
        #expect(Patch.sealed { patch in
            let size = strings[pair].bytes.count
            patch.bytes.replaceSubrange(
                strings[pair].offset + 2 ..< strings[pair].offset + 2 + size,
                with: strings[pair - 1].bytes
            )
        } == .recordsOutOfOrder(.strings))
    }

    @Test func `a string no record refers to is refused`() {
        // A service key that sorts after every string, added at the end of the pool.
        var patch = Patch()
        let end = patch.section(.strings).offset + patch.section(.strings).count
        let extra = [TableString.Kind.serviceKey.rawValue, 4] + Array("zzzz".utf8)
        patch.insert(extra, into: .strings, at: end, added: extra.count)
        #expect(patch.refusal == .notReferenced(.strings))
    }
}
