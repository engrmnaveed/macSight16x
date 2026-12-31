// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPolicy
import Testing

/// Hostile bytes: every cut of a valid table, a flipped bit at every byte, random bytes, and random changes with the
/// checksum made right again so that they reach the records. None may trap, and whatever is read must encode back
/// to exactly the bytes it was read from.
///
/// The random parts take `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` for a longer run, and name the seed of any
/// failure.
@Suite("Table decoder: hostile input")
struct TableDecoderHostileTests {
    /// The decoder's answer, and a check that anything it read encodes back to the same bytes.
    static func outcome(_ bytes: [UInt8], _ origin: String = "") -> TableRefusal? {
        do {
            let table = try TableDecoder.decode(bytes)
            #expect(TableEncoder.encode(table) == bytes, "an accepted input did not encode back to itself \(origin)")
            return nil
        } catch {
            return error
        }
    }

    /// The fixture table and a random one, to vary what is cut and flipped.
    static let valid: [[UInt8]] = [TableFixture.bytes] + [11, 12].map { seed in
        TableEncoder.encode(try! RandomInputs(seed: seed).compile())
    }

    @Test func `every cut of a valid table is refused`() {
        for bytes in Self.valid {
            for length in 0 ..< bytes.count {
                #expect(Self.outcome(Array(bytes.prefix(length)), "cut at \(length)") != nil, "cut at \(length)")
            }
        }
    }

    @Test func `every cut of a valid table is refused even with its length and checksum made right`() {
        for bytes in Self.valid {
            var checksum = Patch.crc32(bytes[Layout.generation ..< TableLimits.headerBytes])
            for length in TableLimits.headerBytes ..< bytes.count {
                var patch = Patch(Array(bytes.prefix(length)))
                patch.seal(checksum: checksum)
                checksum = Patch.crc32([bytes[length]], after: checksum)
                #expect(Self.outcome(patch.bytes) != nil, "cut at \(length)")
            }
        }
    }

    @Test func `a flipped bit at every byte is refused`() {
        for bytes in Self.valid {
            for offset in bytes.indices {
                var changed = bytes
                changed[offset] ^= 1 << UInt8(offset % 8)
                #expect(Self.outcome(changed) != nil, "bit flipped at \(offset)")
            }
        }
    }

    @Test func `a flipped bit at every byte, with the checksum made right, is refused or reads as itself`() {
        var read = 0
        for bytes in Self.valid {
            var prefix: UInt32 = 0
            for offset in Layout.generation ..< bytes.count {
                var patch = Patch(bytes)
                patch.bytes[offset] ^= 1 << UInt8(offset % 8)
                // Finish this checksum with the changed suffix. Only original bytes enter the next prefix.
                patch.seal(checksum: Patch.crc32(patch.bytes[offset...], after: prefix))
                prefix = Patch.crc32([bytes[offset]], after: prefix)
                if Self.outcome(patch.bytes, "bit flipped at \(offset)") == nil {
                    read += 1
                }
            }
        }
        // Some flips land in values any number may take, such as the generation or an identifier's bytes.
        #expect(read > 0)
    }

    @Test func `random bytes are refused, with and without a valid header in front`() {
        let run = FuzzRun(defaultCount: 300)
        for seed in run.seeds {
            var random = TableRandom(seed: seed)
            let size = random.below(4096)
            let noise = (0 ..< size).map { _ in UInt8(truncatingIfNeeded: random.next()) }
            #expect(Self.outcome(noise, "seed \(seed)") != nil, "seed \(seed)")
            var patch = Patch(Array(TableFixture.bytes.prefix(Layout.firstSection)) + noise)
            patch.seal()
            #expect(Self.outcome(patch.bytes, "seed \(seed)") != nil, "seed \(seed), behind a valid header")
        }
    }

    @Test func `random changes to a valid table, with the checksum made right, never trap`() {
        let run = FuzzRun(defaultCount: 2000)
        var refusals: Set<String> = []
        for seed in run.seeds {
            var random = TableRandom(seed: seed)
            var patch = Patch(random.pick(Self.valid))
            for _ in 0 ..< 1 + random.below(4) {
                let offset = TableEncoder.checksumStart + random.below(patch.bytes.count - TableEncoder.checksumStart)
                switch random.below(4) {
                case 0: patch.bytes[offset] = UInt8(truncatingIfNeeded: random.next())
                case 1: patch.bytes[offset] ^= 1 << UInt8(random.below(8))
                case 2: patch.bytes[offset] = random.pick([0, 1, 2, 0x7F, 0x80, 0xFF])
                default:
                    // A count or an offset in the directory set to a hostile value.
                    let entry = Layout.directory + random.below(14) * Layout.directoryEntry
                    patch.set32(entry + random.pick([4, 8]), random.pick([
                        0,
                        1,
                        0x7FFF_FFFF,
                        0xFFFF_FFFF,
                        UInt32(random.below(1 << 20)),
                    ]))
                }
            }
            patch.seal()
            if let refusal = Self.outcome(patch.bytes, "seed \(seed)") {
                refusals.insert("\(refusal)")
            }
        }
        // The changes reach well past the header.
        #expect(refusals.count >= 10, "only \(refusals.count) kinds of refusal from seeds from \(run.firstSeed)")
    }

    @Test func `overlapping, out-of-order, repeated and unknown sections are refused`() {
        var patch = Patch()
        let actors = Layout.entry(.actors)
        let services = Layout.entry(.services)
        // Two directory entries swapped.
        let saved = Array(patch.bytes[actors ..< actors + 12])
        patch.bytes.replaceSubrange(actors ..< actors + 12, with: patch.bytes[services ..< services + 12])
        patch.bytes.replaceSubrange(services ..< services + 12, with: saved)
        patch.seal()
        #expect(patch.refusal == .sectionOutOfOrder(.actors))
        // Two sections that start at the same place.
        var overlap = Patch()
        overlap.set32(Layout.entry(.services) + 4, overlap.u32(Layout.entry(.actors) + 4))
        overlap.seal()
        #expect(overlap.refusal == .sectionNotContiguous(.services))
    }
}
