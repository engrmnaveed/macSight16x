// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// The differential test of the move (M2-09): over many generated inputs, the strict reader with the registry's
/// limits gives exactly what the registry's structural pass gave before it moved (`FrozenStructuralPass`): the same
/// value, or the refusal of the same name.
///
/// The registry's reader is that pass followed by its typed checks, which the move did not change, and the registry
/// puts each structural refusal as its case of the same name (`RegistryRefusal.init(_:)` in SightActorsCore, whose
/// own tests read every refusal through it). So where the two passes agree, the registry reads every input as it did
/// before.
///
/// Each input is made from its own seed, the first seed plus its place in the run, so a failure names the one seed
/// that makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of inputs; to repeat one
/// input, set the seed a failure names and a count of 1.
@Suite("The strict reader against the registry's pass before the move")
struct DataFileReaderDifferentialTests {
    static let defaultCount = 12000

    @Test func `every generated input reads to the same value or the same refusal as before the move`() {
        let environment = ProcessInfo.processInfo.environment
        let firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? Self.defaultCount
        var outcomes: [String: Int] = [:]
        var kinds: [String: Int] = [:]
        var problems: [String] = []
        let clock = ContinuousClock()
        let took = clock.measure {
            for index in 0 ..< count {
                let seed = firstSeed &+ UInt64(index)
                let input = DifferentialInput.make(seed: seed)
                let now = Outcome.now(input.bytes)
                let before = Outcome.before(input.bytes)
                outcomes[now.name, default: 0] += 1
                kinds[input.kind, default: 0] += 1
                if !now.isByteForByte(before), problems.count < 5 {
                    problems.append("seed \(seed) (\(input.kind)): now \(now.name), before \(before.name)")
                }
            }
        }
        print("""
        Differential: \(count) inputs from seed \(firstSeed) in \(took)
        Inputs: \(kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        Outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        """)

        #expect(problems.isEmpty, "\(problems)")
        if count >= Self.defaultCount {
            for name in ["read"] + DataFileRefusal.allCases.map({ "\($0)" }) {
                #expect(outcomes[name, default: 0] > count / 400, "too few inputs were \(name)")
            }
            #expect(outcomes["read", default: 0] > count / 5, "too few inputs read, so too few values were compared")
        }
    }

    @Test func `the frozen reference names its refusals as the reader does`() {
        #expect(FrozenRefusal.allCases.map { "\($0)" } == DataFileRefusal.allCases.map { "\($0)" })
    }

    @Test func `two values are the same only byte for byte, not as Unicode text`() {
        let composed = Outcome.read(.object([DataFileMember(key: "caf\u{E9}", value: .string("\u{E9}"))]))
        let decomposed = Outcome.read(.object([DataFileMember(key: "cafe\u{301}", value: .string("\u{E9}"))]))
        let inValue = Outcome.read(.array([.string("e\u{301}"), .number("1")]))

        #expect(composed.isByteForByte(composed))
        #expect(!composed.isByteForByte(decomposed))
        #expect(!inValue.isByteForByte(.read(.array([.string("\u{E9}"), .number("1")]))))
        #expect(!inValue.isByteForByte(.read(.array([.string("e\u{301}"), .number("1.0")]))))
        #expect(!inValue.isByteForByte(.read(.array([.string("e\u{301}")]))))
        #expect(!inValue.isByteForByte(.refused("notJSON")))
        #expect(Outcome.refused("notJSON").isByteForByte(.refused("notJSON")))
        // Swift's == calls the first two the same; the differential must not.
        if case let .read(first) = composed, case let .read(second) = decomposed {
            #expect(first == second)
        }
    }
}

/// What one reader gave for one input.
enum Outcome {
    case read(DataFileNode)
    case refused(String)

    var name: String {
        switch self {
        case .read: "read"
        case let .refused(name): name
        }
    }

    /// Whether two outcomes are the same, every key, string and number compared byte for byte. Swift's `==` on text
    /// calls two spellings of the same characters equal (an accent as one character, or as a letter and a mark),
    /// which would hide a reader that changed the bytes it was given.
    func isByteForByte(_ other: Outcome) -> Bool {
        switch (self, other) {
        case let (.read(mine), .read(theirs)): Self.sameBytes(mine, theirs)
        case let (.refused(mine), .refused(theirs)): mine == theirs
        default: false
        }
    }

    private static func sameBytes(_ first: DataFileNode, _ second: DataFileNode) -> Bool {
        switch (first, second) {
        case let (.object(mine), .object(theirs)):
            mine.count == theirs.count && zip(mine, theirs).allSatisfy { pair in
                pair.0.key.utf8.elementsEqual(pair.1.key.utf8) && sameBytes(pair.0.value, pair.1.value)
            }
        case let (.array(mine), .array(theirs)):
            mine.count == theirs.count && zip(mine, theirs).allSatisfy { sameBytes($0, $1) }
        case let (.string(mine), .string(theirs)), let (.number(mine), .number(theirs)):
            mine.utf8.elementsEqual(theirs.utf8)
        case let (.bool(mine), .bool(theirs)):
            mine == theirs
        case (.null, .null):
            true
        default:
            false
        }
    }

    /// The strict reader in `SightCore`, with the registry's limits.
    static func now(_ bytes: [UInt8]) -> Outcome {
        do {
            return try .read(DataFileReader.read(bytes, limits: FrozenRegistryLimits.asDataFileLimits))
        } catch {
            return .refused("\(error)")
        }
    }

    /// The registry's structural pass as it was before the move.
    static func before(_ bytes: [UInt8]) -> Outcome {
        do {
            return try .read(FrozenStructuralPass.read(bytes))
        } catch {
            return .refused("\(error)")
        }
    }
}
