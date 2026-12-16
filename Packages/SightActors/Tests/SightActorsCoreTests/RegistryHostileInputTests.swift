// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
import Testing

/// How much processor time reading one input may take in a debug build before the test calls it slow. A release build
/// reads a full file in well under a millisecond (actors-and-agents §3, Cost). It bounds processor time, not the wall
/// clock: a busy machine makes a read wait, and waiting is not the reader's cost (M0-23).
let readingBudget = Duration.milliseconds(500)

/// Reads bytes as a registry file and says how much processor time it took.
func timedRefusal(_ bytes: [UInt8]) -> (refusal: RegistryRefusal?, took: Duration) {
    var refusal: RegistryRefusal?
    let took = processorTime {
        refusal = File.refusal(bytes)
    }
    return (refusal, took)
}

/// Threat case 37: inputs made to be expensive are refused quickly, with no deep recursion.
@Suite("Huge and deeply nested files")
struct HugeAndDeepFileTests {
    @Test func `a 10 MB file is refused for its size alone`() {
        let bytes = [UInt8](repeating: UInt8(ascii: "["), count: 10_000_000)
        let read = timedRefusal(bytes)

        #expect(read.refusal == .tooLarge)
        #expect(read.took < readingBudget)
    }

    @Test func `a file of 100,000 entries is refused, whether too large or within the size`() {
        let entry = File.entry().text
        let large = "{\"schema\":1,\"kind\":\"agents\",\"sequence\":1,\"updated\":\"2026-12-10\",\"agents\":["
            + Array(repeating: entry, count: 100_000).joined(separator: ",") + "]}"
        let small = "{\"schema\":1,\"kind\":\"agents\",\"sequence\":1,\"updated\":\"2026-12-10\",\"agents\":["
            + Array(repeating: "0", count: 100_000).joined(separator: ",") + "]}"

        #expect(timedRefusal(Array(large.utf8)).refusal == .tooLarge)
        let read = timedRefusal(Array(small.utf8))
        #expect(read.refusal == .tooManyEntries)
        #expect(read.took < readingBudget)
    }

    static let deep: [(String, String)] = {
        let arrays = String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000)
        // Objects take more bytes a level: 40,000 levels fill most of the 256 KiB a file may have.
        let objects = String(repeating: "{\"a\":", count: 40000) + "1" + String(repeating: "}", count: 40000)
        let unclosed = String(repeating: "[", count: 200_000)
        let inEntry = "{\"schema\":1,\"agents\":[" + String(repeating: "[", count: 100_000)
        return [
            ("arrays 100,000 deep", arrays),
            ("objects 40,000 deep", objects),
            ("arrays 200,000 deep, never closed", unclosed),
            ("arrays 100,000 deep inside the list of entries", inEntry),
        ]
    }()

    @Test(arguments: deep)
    func `nesting tens of thousands deep is refused at the ninth level, without recursion`(
        _ name: String,
        text: String
    ) {
        let read = timedRefusal(Array(text.utf8))

        #expect(read.refusal == .nestedTooDeep, "\(name)")
        #expect(read.took < readingBudget, "\(name)")
    }

    static let repeatedKeys: [(String, String)] = {
        let file = File.file().text
        let inFile = "{\"schema\":1,\"schema\":1,\"kind\":\"agents\"}"
        let inEntry = file.replacingOccurrences(of: "\"key\":", with: "\"key\":\"a\",\"key\":")
        let escaped = file.replacingOccurrences(of: "\"vendor\":", with: "\"vendor\":\"a\",\"v\\u0065ndor\":")
        return [("in the file", inFile), ("in an entry", inEntry), ("written with an escape", escaped)]
    }()

    @Test(arguments: repeatedKeys)
    func `a key named twice is refused, so no reader's choice between them matters`(_ name: String, text: String) {
        #expect(File.refusal(Array(text.utf8)) == .duplicateKey, "\(name)")
    }

    static let expensive: [FaultCase] = {
        let longString = "\"" + String(repeating: "a", count: 260_000) + "\""
        let longNumber = String(repeating: "7", count: 260_000)
        let members = "{" + (0 ..< 20000).map { "\"k\($0)\":0" }.joined(separator: ",") + "}"
        let unclosed = "\"" + String(repeating: "a", count: 200)
        let escapes = "\"" + String(repeating: "\\u0041", count: 40000) + "\""
        return [
            FaultCase("one long string", .raw(longString), .textTooLong),
            FaultCase("one long number", .raw(longNumber), .textTooLong),
            FaultCase("many members", .raw(members), .tooManyMembers),
            FaultCase("a string never closed", .raw(unclosed), .notJSON),
            FaultCase("escapes only", .raw(escapes), .textTooLong),
        ]
    }()

    @Test(arguments: expensive)
    func `inputs made to be expensive are refused quickly`(_ fault: FaultCase) {
        let read = timedRefusal(fault.file.bytes)

        #expect(read.refusal == fault.refusal, "\(fault.name)")
        #expect(read.took < readingBudget, "\(fault.name)")
    }
}

/// The seeded random test of the structural pass: malformed, cut, huge and deeply nested inputs.
@Suite("Random hostile input")
struct RandomHostileInputTests {
    static let seeds: Range<UInt64> = 0 ..< 1500

    /// A valid file with two entries of both rule kinds, the material the mutations work on.
    static let validFile = File.file(agents: [
        File.entry(match: [File.signature(), File.path()], modelHosts: ["api.agent.example"]),
        File.entry(
            key: "example-runtime",
            name: "Exämple Runtime \u{1F600}",
            kind: "app",
            sessionRoot: false,
            match: [File.signature(team: "EXAMPLETM2", id: "com.example.runtime")],
            modelHosts: [],
            defaultScope: "model-only"
        ),
    ]).bytes

    /// Bytes JSON is made of, and a few it is not, to draw from.
    static let alphabet = Array("{}[]\":,\\ \t\n0123456789-+.eEtrufalsn\"\"\"uABCDEFabcdef/VERIFY".utf8)
        + [0x00, 0x1F, 0x7F, 0x80, 0xBF, 0xC3, 0xA9, 0xED, 0xA0, 0xF0, 0x9F, 0xFF]

    /// Changes, removes or adds one byte at a random place.
    static func change(_ bytes: inout [UInt8], using random: inout SeededGenerator) {
        let index = random.below(bytes.count)
        switch random.below(3) {
        case 0: bytes[index] = alphabet[random.below(alphabet.count)]
        case 1: bytes.remove(at: index)
        default: bytes.insert(alphabet[random.below(alphabet.count)], at: index)
        }
    }

    static func input(seed: UInt64) -> [UInt8] {
        var random = SeededGenerator(state: seed)
        var bytes = validFile
        switch random.below(6) {
        case 0:
            // A few bytes of the valid file changed, removed or added.
            for _ in 0 ..< 1 + random.below(4) {
                change(&bytes, using: &random)
            }
        case 1:
            // The valid file cut short.
            bytes = Array(bytes.prefix(random.below(bytes.count)))
        case 2:
            // A stretch of the valid file repeated in place.
            let start = random.below(bytes.count)
            let end = min(bytes.count, start + 1 + random.below(64))
            let stretch = bytes[start ..< end]
            for _ in 0 ..< 1 + random.below(8) {
                bytes.insert(contentsOf: stretch, at: start)
            }
        case 3:
            // Random JSON-like bytes.
            bytes = (0 ..< random.below(2048)).map { _ in alphabet[random.below(alphabet.count)] }
        case 4:
            // Deep nesting of random brackets and keys at a random place.
            let opener: [UInt8] = random.chance(50) ? Array("[".utf8) : Array("{\"a\":".utf8)
            let depth = 1 + random.below(60000)
            let nest = (0 ..< depth).flatMap { _ in random.chance(80) ? opener : Array("[{\"b\":".utf8) }
            bytes.insert(contentsOf: nest, at: random.below(bytes.count))
        default:
            // Something huge, at or past the size limit.
            let size = RegistryLimits.fileBytes - 64 + random.below(128)
            let fill = alphabet[random.below(alphabet.count)]
            bytes = Array("[\"".utf8) + [UInt8](repeating: fill, count: size)
        }
        return bytes
    }

    /// What reading one input gave: how it ended, the processor time it took, and what was wrong, if anything.
    struct Trial {
        var outcome: String
        var took: Duration
        var problem: String?
        /// Whether the structural pass's value was held against Foundation's reader. It is not where the two are
        /// documented to differ (`ReaderDifferences`), and it is not when the structural pass refuses the input.
        var compared = false
    }

    static func trial(seed: UInt64) -> Trial {
        trial(bytes: input(seed: seed), name: "seed \(seed)")
    }

    static func trial(bytes: [UInt8], name: String) -> Trial {
        var result: Result<JSONNode, RegistryRefusal> = .failure(.notJSON)
        var refusal: RegistryRefusal?
        let took = processorTime {
            result = structure(bytes)
            refusal = File.refusal(bytes)
        }
        let late = took > readingBudget ? "\(name): took \(took)" : nil
        switch result {
        case let .success(node):
            let outcome = refusal.map { "\($0)" } ?? "read"
            // Foundation's reader is held to the structural pass only where the two are documented to agree. Where
            // they are documented to differ, the structural pass decides, and the difference has cases of its own.
            guard !ReaderDifferences.involves(node) else {
                return Trial(outcome: outcome, took: took, problem: late)
            }
            let theirs = try? JSONSerialization.jsonObject(with: Data(bytes), options: .fragmentsAllowed)
            let agrees = theirs.map { foundationValue(node).isEqual($0) } ?? false
            let problem = agrees ? late : "\(name): the structural pass read what Foundation's reader did not"
            return Trial(outcome: outcome, took: took, problem: problem, compared: true)
        case let .failure(structural):
            let problem = refusal == structural ? late : "\(name): refused for a reason besides its structure"
            return Trial(outcome: "\(structural)", took: took, problem: problem)
        }
    }

    @Test func `every input is refused or read quickly, and agrees with Foundation's reader where both agree`() {
        let trials = Self.seeds.map(Self.trial)
        let problems = trials.compactMap(\.problem)
        let outcomes = Dictionary(trials.map { ($0.outcome, 1) }, uniquingKeysWith: +)
        let slowest = trials.map(\.took).max() ?? .zero
        let compared = trials.filter(\.compared).count
        print("Random hostile input: \(Self.seeds.count) inputs, slowest \(slowest)")
        print("Held against Foundation's reader: \(compared); the rest are refused or in a documented difference")
        print("Outcomes: \(outcomes.sorted { $0.key < $1.key })")

        #expect(problems.isEmpty, "\(problems.prefix(5))")
        #expect(compared > 0, "no input was held against Foundation's reader")
        // The inputs reach every structural refusal and the typed checks behind them.
        for expected in ["notJSON", "notUTF8", "nestedTooDeep", "duplicateKey", "textTooLong", "tooLarge", "read"] {
            #expect(outcomes[expected, default: 0] > 0, "no input was \(expected)")
        }
    }

    @Test func `every prefix of a valid file is refused`() {
        var problems: [Int] = []
        for length in 0 ..< Self.validFile.count {
            let refusal = File.refusal(Array(Self.validFile.prefix(length)))
            if refusal != .notJSON, refusal != .notUTF8 {
                problems.append(length)
            }
        }

        #expect(problems.isEmpty, "prefixes not refused as cut: \(problems.prefix(5))")
        #expect(File.refusal(Self.validFile) == nil)
    }
}
