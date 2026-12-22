// SPDX-License-Identifier: Apache-2.0

@testable import S3Tally
import S3TestSupport
import SightCapture
import Testing

struct FramerTests {
    private static let packets = SampleFile.packets.map { Frames.ethernet($0.bytes) }

    /// Two sections of either byte order, interfaces described among the packets, and a block for local use.
    private static func stream() -> [UInt8] {
        let first = [Capture.interface(.ethernet, "en0"), Capture.packet(packets[0])]
            + [Capture.interface(.ethernet, "en1"), Capture.localBlock(7)]
            + [Capture.packet(packets[1], on: 1), Capture.packet(packets[2])]
        return Capture.bytes(first) + Capture.bytes(
            [Capture.interface(.ethernet), Capture.packet(packets[3])], .bigEndian
        )
    }

    /// What the reader makes of every run, repeated blocks left out.
    private static func blocks(_ bytes: [UInt8], chunk: Int) -> (blocks: [PcapngBlock], refusal: BlockFramer.Refusal?) {
        var framer = BlockFramer()
        var found: [PcapngBlock] = []
        for start in stride(from: 0, to: bytes.count, by: chunk) {
            framer.append(bytes[start ..< min(bytes.count, start + chunk)])
            while let run = framer.next() {
                var reader = PcapngReader(bytes: run.bytes, keepingBodiesOf: [Capture.localType])
                var blocks: [PcapngBlock] = []
                while let block = try? reader.next() {
                    blocks.append(block)
                }
                #expect(reader.report.stop == nil)
                #expect(blocks.count == run.repeated + run.types.count)
                found += blocks.dropFirst(run.repeated)
            }
        }
        return (found, framer.refusal)
    }

    @Test(arguments: [1, 3, 28, 100, 100_000])
    func `however the pipe cuts the stream, the blocks are those of the whole`(chunk: Int) throws {
        let bytes = Self.stream()
        var reader = PcapngReader(bytes: bytes, keepingBodiesOf: [Capture.localType])
        var whole: [PcapngBlock] = []
        while let block = try reader.next() {
            whole.append(block)
        }
        let (blocks, refusal) = Self.blocks(bytes, chunk: chunk)
        #expect(refusal == nil)
        #expect(blocks == whole)
        #expect(whole.count == 10)
    }

    @Test func `a stream that breaks the rules is refused with its reason`() {
        let section = Capture.bytes([])
        func u32(_ value: UInt64) -> [UInt8] {
            Frames.little(value, 4)
        }
        func version(_ major: UInt8, _ minor: UInt8) -> [UInt8] {
            section[0 ..< 12] + [major, 0, minor, 0] + section[16...]
        }
        let cases: [(BlockFramer.Refusal, [UInt8])] = [
            (.notPcapng, [0xD4, 0xC3, 0xB2, 0xA1] + [UInt8](repeating: 0, count: 20)),
            (.notPcapng, [UInt8](repeating: 0, count: 64)),
            (.badByteOrder, section[0 ..< 8] + [1, 2, 3, 4] + section[12...]),
            (.unsupportedVersion, version(2, 0)),
            (.unsupportedVersion, version(1, 1)),
            (.badLength, section + u32(6) + u32(8) + u32(8)),
            (.badLength, section + u32(6) + u32(14) + u32(0) + u32(0)),
            (.badLength, section + u32(6) + u32(16) + u32(0) + u32(12)),
            (.blockTooLarge, section + u32(6) + u32(UInt64(PcapngLimits.blockBytes) + 4)),
            (.blockTooLarge, section + u32(6) + u32(0xFFFF_FFFC)),
        ]
        for (refusal, bytes) in cases {
            #expect(Self.blocks(bytes, chunk: 7).refusal == refusal)
        }
    }

    @Test func `a section with too many interfaces is refused`() {
        let one = Capture.interface(.ethernet)
        let most = Capture.bytes([PcapngBlock](repeating: one, count: PcapngLimits.interfacesPerSection))
        #expect(Self.blocks(most, chunk: 100_000).refusal == nil)
        let extra = Capture.bytes([one])[28...]
        let (blocks, refusal) = Self.blocks(most + extra, chunk: 100_000)
        #expect(refusal == .tooManyInterfaces)
        #expect(blocks.count == 1 + PcapngLimits.interfacesPerSection, "those in front of it are handed on")
    }

    @Test func `decryption secrets are dropped and counted, never handed on`() {
        let secrets = Frames.little(10, 4) + Frames.little(24, 4) + [UInt8](repeating: 0x41, count: 12)
            + Frames.little(24, 4)
        var framer = BlockFramer()
        framer.append((Capture.bytes([Capture.interface(.raw)]) + secrets)[...])
        let run = framer.next()
        #expect(run?.types == [0x0A0D_0D0A, 1])
        #expect(run?.bytes.contains(0x41) == false)
        #expect(framer.secretsDropped == 1)
    }

    @Test func `no more is held than one block and one read`() {
        var framer = BlockFramer()
        let section = Capture.bytes([])
        let largest = PcapngLimits.blockBytes
        framer.append((section + Frames.little(6, 4) + Frames.little(UInt64(largest), 4))[...])
        let chunk = [UInt8](repeating: 0, count: TallyRun.readBytes)
        var most = 0
        while framer.refusal == nil, most < 4 * largest {
            framer.append(chunk[...])
            while framer.next() != nil {}
            most = max(most, framer.heldBytes)
        }
        // The block's last length is 0, so it is refused as soon as it is whole.
        #expect(framer.refusal == .badLength)
        #expect(most < largest + TallyRun.readBytes)
    }
}

struct SequenceTests {
    private func tracker(_ parts: [(UInt32, UInt32)]) -> SequenceTracker {
        var tracker = SequenceTracker()
        for (sequence, length) in parts {
            tracker.take(sequence, length: length, isOpening: false)
        }
        return tracker
    }

    @Test func `packets in order leave nothing missing`() {
        let tracker = tracker([(100, 10), (110, 0), (110, 20), (130, 5)])
        #expect(tracker.missingBytes == 0 && tracker.holesOpened == 0 && tracker.repeats == 0)
    }

    @Test func `a hole is missing until a late packet fills it`() {
        #expect(tracker([(0, 10), (30, 10)]).missingBytes == 20)
        let filled = tracker([(0, 10), (30, 10), (10, 20)])
        #expect(filled.missingBytes == 0 && filled.holesOpened == 1 && filled.repeats == 0)
        #expect(tracker([(0, 10), (30, 10), (15, 5)]).missingBytes == 15)
        #expect(tracker([(0, 10), (30, 10), (15, 5), (10, 5), (20, 10)]).missingBytes == 0)
        #expect(tracker([(0, 10), (30, 10), (5, 100)]).missingBytes == 0)
        // An empty packet ahead shows that something before it was not seen.
        #expect(tracker([(0, 10), (30, 0)]).missingBytes == 20)
    }

    @Test func `a packet that brings nothing new is a repeat`() {
        let tracker = tracker([(0, 10), (10, 10), (0, 10), (15, 5)])
        #expect(tracker.repeats == 2 && tracker.missingBytes == 0)
    }

    @Test func `the numbers wrap round`() {
        #expect(tracker([(0xFFFF_FFF0, 16), (0, 4)]).missingBytes == 0)
        let wrapped = tracker([(0xFFFF_FFF0, 4), (4, 4)])
        #expect(wrapped.missingBytes == 16 && wrapped.restarts == 0)
    }

    @Test func `a jump too far to be the same connection starts again`() {
        let tracker = tracker([(0, 10), (0x7000_0000, 10), (0x7000_000A, 1)])
        #expect(tracker.restarts == 1 && tracker.missingBytes == 0)
    }

    @Test func `more holes than are followed are still all missing`() {
        let parts = (0 ..< 10).map { (UInt32($0 * 100), UInt32(10)) }
        #expect(tracker(parts).missingBytes == 9 * 90)
    }

    @Test func `jumps ahead add up, however many empty packets make them`() {
        let largest = UInt32(SequenceTracker.largestJump)
        var tracker = SequenceTracker()
        tracker.take(9, length: 0, isOpening: true)
        for count in 1 ... 40 {
            tracker.take(9 &+ largest &* UInt32(count), length: 0, isOpening: false)
            #expect(tracker.missingBytes == UInt64(count) * UInt64(largest))
        }
        #expect(tracker.restarts == 0 && tracker.repeats == 0)
    }

    /// Jumps as large as are taken, small ones and any others, forward and back, with and without bytes.
    @Test func `no order of jumps and lengths traps, and jumps ahead alone always add up`() {
        var random = SeededGenerator(seed: 0x10AD)
        let largest = UInt32(SequenceTracker.largestJump)
        for run in 0 ..< 4000 {
            let isAheadOnly = run.isMultiple(of: 2)
            var tracker = SequenceTracker()
            var next = UInt32.random(in: 0 ... .max, using: &random)
            var skipped: UInt64 = 0
            tracker.take(next, length: 0, isOpening: true)
            for _ in 0 ..< 60 {
                let jumps = [largest, largest - 1, largest / 2, 1, UInt32.random(in: 0 ... largest, using: &random)]
                let jump = jumps[Int.random(in: 0 ..< jumps.count, using: &random)]
                if isAheadOnly {
                    next &+= jump
                    skipped += UInt64(jump)
                    tracker.take(next, length: 0, isOpening: false)
                    #expect(tracker.missingBytes == skipped)
                    continue
                }
                let steps = [jump, 0 &- jump, UInt32.random(in: 0 ... .max, using: &random), 0]
                let lengths = [0, 0, 1, largest, .max, UInt32.random(in: 0 ... .max, using: &random)]
                next &+= steps[Int.random(in: 0 ..< steps.count, using: &random)]
                let length = lengths[Int.random(in: 0 ..< lengths.count, using: &random)]
                tracker.take(next, length: length, isOpening: Int.random(in: 0 ..< 9, using: &random) == 0)
            }
            #expect(tracker.missingBytes <= 61 * 4 * UInt64(largest))
        }
    }

    /// Against a plain model: the set of every byte seen. While no more than four holes are open, both must agree.
    @Test func `it agrees with a model that remembers every byte`() {
        var random = SeededGenerator(seed: 0x5E90)
        for _ in 0 ..< 3000 {
            var tracker = SequenceTracker()
            let base = UInt32.random(in: 0 ... .max, using: &random)
            var seen = Set<Int>()
            var end = 0
            var mostHoles = 0
            tracker.take(base, length: 0, isOpening: true)
            for _ in 0 ..< 12 {
                let start = max(0, end + Int.random(in: -40 ... 20, using: &random))
                let length = Int.random(in: 0 ... 30, using: &random)
                tracker.take(base &+ UInt32(start), length: UInt32(length), isOpening: false)
                seen.formUnion(start ..< start + length)
                end = max(end, start + length)
                let holes = (0 ..< end).count { !seen.contains($0) && ($0 == 0 || seen.contains($0 - 1)) }
                mostHoles = max(mostHoles, holes)
            }
            if mostHoles <= 4 {
                #expect(tracker.missingBytes == UInt64(end - seen.count))
            } else {
                #expect(tracker.missingBytes >= UInt64(end - seen.count))
            }
        }
    }
}
