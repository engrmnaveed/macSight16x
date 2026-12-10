// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// The seeded random tests of the DNS answer parser and the TLS ClientHello parser (security-privacy §5 item 7).
///
/// Each input is made from its own seed, the first seed plus its place in the run, so a failure names the one seed
/// that makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of inputs; to repeat one
/// input, set the seed a failure names and a count of 1. A trap stops the test process, so getting to the end
/// means nothing trapped. The default counts keep each test to about two seconds in a debug build.
@Suite("Name sources: random input")
struct NameSourceFuzzTests {
    static let dnsDefaultCount = 60000
    static let tlsDefaultCount = 12000

    @Test func `random and changed DNS messages never trap, read the same twice and give only usable names`() {
        let run = FuzzRun(defaultCount: Self.dnsDefaultCount)
        var tally = FuzzTally()
        let clock = ContinuousClock()
        let took = clock.measure {
            for index in 0 ..< run.count {
                let seed = run.firstSeed &+ UInt64(index)
                let input = DNSFuzzInput.make(seed: seed)
                let reading = readDNS(input.bytes)
                let depth = DNSFuzzInput.depth(input.bytes, reading)
                tally.count(DNSFuzzInput.outcome(reading), mutated: input.isMutated, depth: depth)
                if let problem = DNSFuzzInput.problem(with: reading, of: input.bytes) {
                    tally.problem("seed \(seed): \(problem)")
                }
            }
        }
        print(tally.report(parser: "DNS answers", run: run, took: took))

        #expect(tally.problems.isEmpty, "\(tally.problemCount) problems, the first: \(tally.problems)")
        if run.count >= Self.dnsDefaultCount {
            #expect(tally.share(atLeast: 1) > 0.4, "too few changed messages reach the answer section")
            #expect(tally.share(atLeast: 2) > 0.1, "too few changed messages give an answer from their records")
            for outcome in [
                "answer with addresses",
                "notUsed.notAResponse",
                "malformed.cutShort",
                "malformed.pointerNotBackward",
                "malformed.reservedLabelType",
                "malformed.addressLength",
                "malformed.aliasLength",
                "malformed.pointerIntoHeader",
            ] {
                #expect(tally.outcomes[outcome, default: 0] > 0, "no input was \(outcome)")
            }
        }
    }

    @Test func `random and changed hellos never trap, read the same twice, and a definite answer never changes`() {
        let run = FuzzRun(defaultCount: Self.tlsDefaultCount)
        var tally = FuzzTally()
        let clock = ContinuousClock()
        let took = clock.measure {
            for index in 0 ..< run.count {
                let seed = run.firstSeed &+ UInt64(index)
                var random = FuzzRandom(state: seed)
                let input = TLSFuzzInput.make(using: &random)
                let reading = readHello(input.bytes)
                tally.count(TLSFuzzInput.outcome(reading), mutated: input.isMutated, depth: TLSFuzzInput.depth(reading))
                if let problem = TLSFuzzInput.problem(with: reading, of: input.bytes, using: &random) {
                    tally.problem("seed \(seed): \(problem)")
                }
            }
        }
        print(tally.report(parser: "ClientHellos", run: run, took: took))

        #expect(tally.problems.isEmpty, "\(tally.problemCount) problems, the first: \(tally.problems)")
        if run.count >= Self.tlsDefaultCount {
            #expect(tally.share(atLeast: 1) > 0.3, "too few changed hellos get past the records into the body")
            #expect(tally.share(atLeast: 2) > 0.25, "too few changed hellos reach the extensions")
            for outcome in [
                "hello with a name",
                "notTLS",
                "needMoreBytes",
                "malformed.serverName",
                "malformed.extensionsBlock",
                "malformed.extensionData",
                "malformed.recordNotHandshake",
                "malformed.notAlignedWithRecord",
                "malformed.cipherSuites",
                "malformed.sessionID",
            ] {
                #expect(tally.outcomes[outcome, default: 0] > 0, "no input was \(outcome)")
            }
        }
    }
}

extension NameSourceFuzzTests {
    /// The same inputs as the test above, each read by a caller that waits each time for the count: from the first
    /// byte, and from two random cuts.
    @Test func `random and changed hellos ask for a byte or more, and a caller waiting for it never passes a hello`() {
        let run = FuzzRun(defaultCount: Self.tlsDefaultCount)
        var tally = FuzzTally()
        var callers = 0
        var mostReadings = 0
        var readings = 0
        let clock = ContinuousClock()
        let took = clock.measure {
            for index in 0 ..< run.count {
                let seed = run.firstSeed &+ UInt64(index)
                var random = FuzzRandom(state: seed)
                let input = TLSFuzzInput.make(using: &random)
                let whole = readHello(input.bytes)
                tally.count(whole.comesFromWholeMessage ? "from a whole message" : "not", mutated: false, depth: 0)
                let cuts = [1] + (0 ..< 2).map { _ in random.below(input.bytes.count + 1) }
                for cut in cuts {
                    let caller = TLSFuzzInput.countProblem(input.bytes, from: cut, whole: whole)
                    callers += 1
                    readings += caller.readings
                    if cut == 1 {
                        mostReadings = max(mostReadings, caller.readings)
                    }
                    if let problem = caller.problem {
                        tally.problem("seed \(seed): \(problem)")
                    }
                }
            }
        }
        print("""
        ClientHello counts: \(run.count) inputs from seed \(run.firstSeed) in \(took); \(callers) callers read \
        \(readings) times in all, at most \(mostReadings) times from the first byte
        Outcomes: \(tally.outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        """)

        #expect(tally.problems.isEmpty, "\(tally.problemCount) problems, the first: \(tally.problems)")
        if run.count >= Self.tlsDefaultCount {
            #expect(tally.outcomes["from a whole message", default: 0] > run.count / 4)
        }
    }
}

/// The seed and count of one run, from the environment or the defaults.
struct FuzzRun {
    let firstSeed: UInt64
    let count: Int

    init(defaultCount: Int) {
        let environment = ProcessInfo.processInfo.environment
        firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
    }
}

/// What a run found: outcomes by kind, how deep the changed inputs reached, and the first problems.
///
/// Depth 0 stops in the framing. Depth 1 gets past it: for DNS, past the header and question into the answer
/// records; for a ClientHello, past the records into the body. Depth 2 goes deepest: a DNS answer read from its
/// records; a ClientHello's extensions walked.
struct FuzzTally {
    var outcomes: [String: Int] = [:]
    var mutated = 0
    var mutatedAtDepth = [0, 0, 0]
    var problems: [String] = []
    var problemCount = 0

    func share(atLeast depth: Int) -> Double {
        mutated == 0 ? 0 : Double(mutatedAtDepth[depth...].reduce(0, +)) / Double(mutated)
    }

    mutating func count(_ outcome: String, mutated isMutated: Bool, depth: Int) {
        outcomes[outcome, default: 0] += 1
        if isMutated {
            mutated += 1
            mutatedAtDepth[depth] += 1
        }
    }

    mutating func problem(_ text: String) {
        problemCount += 1
        if problems.count < 5 {
            problems.append(text)
        }
    }

    func report(parser: String, run: FuzzRun, took: Duration) -> String {
        let past = String(format: "%.1f", share(atLeast: 1) * 100)
        let deepest = String(format: "%.1f", share(atLeast: 2) * 100)
        return """
        \(parser): \(run.count) inputs from seed \(run.firstSeed) in \(took); of \(mutated) changed inputs, \
        \(past)% got past the framing and \(deepest)% reached the deepest structure
        Outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        """
    }
}

/// A small, fast generator whose output depends only on its seed (SplitMix64).
struct FuzzRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`, which must be above zero.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(max(1, bound)))
    }

    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }

    mutating func bytes(_ count: Int) -> [UInt8] {
        (0 ..< count).map { _ in UInt8(truncatingIfNeeded: next()) }
    }
}

/// Changes valid messages the way hostile or broken senders do: flipped bits, edited lengths, cuts and splices.
enum Mutator {
    static let interesting: [UInt8] = [
        0,
        1,
        2,
        3,
        4,
        0x0F,
        0x10,
        0x16,
        0x1F,
        0x20,
        0x2E,
        0x3F,
        0x40,
        0x41,
        0x5F,
        0x7F,
        0x80,
        0xBF,
        0xC0,
        0xC1,
        0xFE,
        0xFF,
    ]

    /// Makes one change at a random place from `focus` on, or anywhere if the bytes end before it.
    static func mutate(
        _ bytes: inout [UInt8],
        fields: [ByteWriter.LengthField],
        donors: [[UInt8]],
        focus: Int = 0,
        using random: inout FuzzRandom
    ) {
        guard !bytes.isEmpty else { return }
        let from = focus < bytes.count ? focus : 0
        let index = from + random.below(bytes.count - from)
        switch random.below(9) {
        case 0:
            bytes[index] ^= UInt8(1) << UInt8(random.below(8))
        case 1:
            bytes[index] = interesting[random.below(interesting.count)]
        case 2, 3:
            let focused = fields.filter { $0.offset >= from }
            editLength(&bytes, fields: focused.isEmpty ? fields : focused, using: &random)
        case 4:
            bytes = Array(bytes.prefix(index))
        case 5:
            let donor = donors[random.below(donors.count)]
            let start = random.below(donor.count)
            let stretch = donor[start ..< min(donor.count, start + 1 + random.below(48))]
            let end = min(bytes.count, index + random.below(48))
            bytes.replaceSubrange(index ..< end, with: stretch)
        case 6:
            let stretch = bytes[index ..< min(bytes.count, index + 1 + random.below(32))]
            bytes.insert(contentsOf: stretch, at: random.below(bytes.count + 1))
        case 7:
            bytes.removeSubrange(index ..< min(bytes.count, index + 1 + random.below(16)))
        default:
            bytes.insert(contentsOf: random.bytes(1 + random.below(8)), at: index)
        }
    }

    /// Sets one length field to a value near a boundary: 0, 1, its largest, one either side of its own value, or
    /// one past what is left.
    static func editLength(_ bytes: inout [UInt8], fields: [ByteWriter.LengthField], using random: inout FuzzRandom) {
        let fitting = fields.filter { $0.offset + $0.width <= bytes.count }
        guard !fitting.isEmpty else { return }
        let field = fitting[random.below(fitting.count)]
        let current = bytes[field.offset ..< field.offset + field.width].reduce(0) { $0 << 8 | Int($1) }
        let left = bytes.count - field.offset - field.width
        let choices = [0, 1, field.maximum, current + 1, current - 1, left, left + 1, random.below(field.maximum + 1)]
        let value = min(field.maximum, max(0, choices[random.below(choices.count)]))
        bytes = bytes.setting(value, at: field.offset, width: field.width)
    }
}
