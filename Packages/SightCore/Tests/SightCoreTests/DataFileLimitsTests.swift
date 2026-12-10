// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// Text nested `depth` deep, objects and arrays in turn, around one number.
func nesting(_ depth: Int) -> [UInt8] {
    var bytes: [UInt8] = []
    for level in 0 ..< depth {
        bytes += level.isMultiple(of: 2) ? Array("[".utf8) : Array("{\"a\":".utf8)
    }
    bytes += Array("0".utf8)
    for level in (0 ..< depth).reversed() {
        bytes += level.isMultiple(of: 2) ? Array("]".utf8) : Array("}".utf8)
    }
    return bytes
}

/// An object of `count` members, keys `k0` and on.
func members(_ count: Int) -> [UInt8] {
    Array(("{" + (0 ..< count).map { "\"k\($0)\":\($0)" }.joined(separator: ",") + "}").utf8)
}

/// Limits as large as a caller can ask for.
let largestLimits = DataFileLimits(
    fileBytes: .max,
    depth: .max,
    stringBytes: .max,
    numberBytes: .max,
    objectMembers: .max
)

@Suite("The limits of the strict reader")
struct DataFileLimitsTests {
    @Test func `a limit above its maximum is held to it, one below zero to zero, and any other is kept`() {
        let low = DataFileLimits(fileBytes: -1, depth: -5, stringBytes: .min, numberBytes: -1, objectMembers: -1)
        let kept = DataFileLimits(fileBytes: 7, depth: 64, stringBytes: 9, numberBytes: 10, objectMembers: 128)

        #expect(largestLimits == DataFileLimits(
            fileBytes: .max,
            depth: DataFileLimits.maximumDepth,
            stringBytes: .max,
            numberBytes: .max,
            objectMembers: DataFileLimits.maximumObjectMembers
        ))
        #expect(largestLimits.depth == DataFileLimits.maximumDepth)
        #expect(largestLimits.objectMembers == DataFileLimits.maximumObjectMembers)
        let lowValues: [Int] = [low.fileBytes, low.depth, low.stringBytes, low.numberBytes, low.objectMembers]
        let keptValues: [Int] = [kept.fileBytes, kept.depth, kept.stringBytes, kept.numberBytes, kept.objectMembers]
        #expect(lowValues == [0, 0, 0, 0, 0])
        #expect(keptValues == [7, 64, 9, 10, 128])
        #expect(DataFileLimits(fileBytes: 1, depth: 65, stringBytes: 1, numberBytes: 1, objectMembers: 129)
            == DataFileLimits(fileBytes: 1, depth: 64, stringBytes: 1, numberBytes: 1, objectMembers: 128))
    }

    @Test func `the largest limits read the deepest nesting and the most members, and refuse one more`() {
        let deepest = DataFileLimits.maximumDepth
        let most = DataFileLimits.maximumObjectMembers

        #expect(readDataFile(nesting(deepest), largestLimits).refusal == nil)
        #expect(readDataFile(nesting(deepest + 1), largestLimits).refusal == .nestedTooDeep)
        #expect(readDataFile(nesting(100_000), largestLimits).refusal == .nestedTooDeep)
        #expect(readDataFile(members(most), largestLimits).refusal == nil)
        #expect(readDataFile(members(most + 1), largestLimits).refusal == .tooManyMembers)
        #expect(readDataFile(members(40000), largestLimits).refusal == .tooManyMembers)
    }

    @Test func `a value at the deepest nesting is read, compared and freed on a thread with a 512 KiB stack`() async {
        let problems = await withCheckedContinuation { (continuation: CheckedContinuation<[String], Never>) in
            let thread = Thread {
                continuation.resume(returning: Self.readCompareAndFreeDeepest())
            }
            thread.stackSize = 512 * 1024
            thread.start()
        }

        #expect(problems.isEmpty, "\(problems)")
    }

    /// Reads the deepest nesting twice and compares the two values; reads it with something after it, which is
    /// refused once the value is built; and reads one level more, refused as it opens. Every value is freed on the
    /// way out. What went wrong, if anything; a stack too small for this traps instead.
    private static func readCompareAndFreeDeepest() -> [String] {
        var problems: [String] = []
        let bytes = nesting(DataFileLimits.maximumDepth)
        do {
            let first = try DataFileReader.read(bytes, limits: largestLimits)
            let second = try DataFileReader.read(bytes, limits: largestLimits)
            if first != second {
                problems.append("two reads of the same bytes differ")
            }
        } catch {
            problems.append("the deepest nesting was refused: \(error)")
        }
        if readDataFile(bytes + Array("x".utf8), largestLimits).refusal != .notJSON {
            problems.append("the deepest nesting with something after it was not refused as not JSON")
        }
        if readDataFile(nesting(DataFileLimits.maximumDepth + 1), largestLimits).refusal != .nestedTooDeep {
            problems.append("one level past the deepest was not refused")
        }
        return problems
    }
}
