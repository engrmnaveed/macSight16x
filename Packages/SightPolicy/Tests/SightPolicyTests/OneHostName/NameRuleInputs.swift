// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The inputs the differential test runs every rule on: a structured set that is the same on every run, and seeded
/// random text, each from its own seed so that a failure names the one seed that makes it.
enum NameRuleInputs {
    /// One input and where it came from: `structured` or the seed that made it.
    struct Input {
        let bytes: [UInt8]
        let seed: UInt64?

        var origin: String {
            seed.map { "seed \($0)" } ?? "structured input"
        }
    }

    /// The seed and count of the random part, from `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` or the defaults.
    struct Run {
        static let defaultCount = 40000

        let firstSeed: UInt64
        let count: Int

        init() {
            let environment = ProcessInfo.processInfo.environment
            firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
            count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? Self.defaultCount
        }
    }

    static func all(_ run: Run) -> [Input] {
        structured.map { Input(bytes: $0, seed: nil) }
            + (0 ..< run.count).map { index in
                let seed = run.firstSeed &+ UInt64(index)
                return Input(bytes: random(seed: seed), seed: seed)
            }
    }

    /// Every string over the symbols that matter to the rules, up to five symbols; every string of `a` and dots up to
    /// ten; every byte value put in, and put in place of, every position of short names; names around every length
    /// limit; and the cases the documents name.
    static let structured: [[UInt8]] = exhaustive(["a", "A", "1", "-", "_", "."], maxLength: 5)
        + exhaustive(["a", "."], maxLength: 10)
        + everyByte(["ab.cd", "a.b", "abc", "xn--a.b", "ab.c1", "a.b."])
        + lengths()
        + named.map { Array($0.utf8) }

    static func exhaustive(_ alphabet: [String], maxLength: Int) -> [[UInt8]] {
        var all: [[UInt8]] = [[]]
        var layer: [[UInt8]] = [[]]
        for _ in 0 ..< maxLength {
            layer = layer.flatMap { prefix in alphabet.map { prefix + Array($0.utf8) } }
            all += layer
        }
        return all
    }

    static func everyByte(_ bases: [String]) -> [[UInt8]] {
        var all: [[UInt8]] = []
        for base in bases.map({ Array($0.utf8) }) {
            for position in 0 ... base.count {
                for value in UInt8.min ... UInt8.max {
                    var inserted = base
                    inserted.insert(value, at: position)
                    all.append(inserted)
                    if position < base.count {
                        var replaced = base
                        replaced[position] = value
                        all.append(replaced)
                    }
                }
            }
        }
        return all
    }

    /// Labels of 1, 62, 63 and 64 bytes in each place, and names of 248 to 258 bytes ending in each kind of last
    /// label, with and without a final dot.
    static func lengths() -> [[UInt8]] {
        var all: [[UInt8]] = []
        for size in [1, 62, 63, 64] {
            for place in 0 ..< 3 {
                var labels = ["ab", "cd", "ef"]
                labels[place] = String(repeating: place == 2 ? "z" : "a", count: size)
                let name = labels.joined(separator: ".")
                all += [name, name + ".", name + "..", name.uppercased()].map { Array($0.utf8) }
            }
        }
        for total in 248 ... 258 {
            for last in ["c", "1", "_", "-", "C", "xn--c"] {
                var body = ""
                while body.utf8.count + 63 + last.utf8.count + 1 <= total {
                    body += String(repeating: "b", count: 62) + "."
                }
                let pad = total - body.utf8.count - last.utf8.count
                if pad > 1 {
                    body += String(repeating: "d", count: pad - 1) + "."
                } else if pad == 1 {
                    body = "e" + body
                }
                let name = body + last
                all += [name, name + ".", String(name.dropFirst())].map { Array($0.utf8) }
            }
            let ones = [String](repeating: "a", count: (total + 1) / 2).joined(separator: ".")
            all += [ones, ones + ".", "1" + ones.dropFirst()].map { Array($0.utf8) }
        }
        return all
    }

    static let named: [String] = [
        "", ".", "..", "a", "a.", "a..", ".a", "localhost", "localhost.", "LOCALHOST", "a.b", "code.example",
        "Code.Example.", "1password.example", "x.1password", "host.1a", "host.123", "123", "1", "0", "1e1",
        "0x7f000001", "0x7f.0.0.1", "api.0x7f", "1.2.3.0x4", "203.0.113.7", "203.0.113.7.", "127.0.0.1", "0.0.0.0",
        "::", "::1", "[::1]", "[2001:db8::1]", "2001:db8::1", "::ffff:127.0.0.1", "*.example", "*", "*.",
        "*.code.example", "xn--", "xn--.example", "xn---.example", "xn--a.example", "xn--zzzzzzzzzz.example",
        "XN--LS8H.example", "xn--ls8h.example", "ab--cd.example", "a-.example", "-a.example", "-.example",
        "_.example", "_dmarc.example", "a_b.example", "example._tcp", "example.-a", "example.a-", "example._",
        "code.example:443", "user@code.example", "code%2Eexample", "code\\example", "b\u{FC}cher.example",
        "\u{212A}it.example", "code\u{FF0E}example", "code\u{3002}example", "\u{0441}ode.example",
        "co\u{00AD}de.example", "code\u{200B}.example", "a.b.c.d.e.f", "7.113.0.203.in-addr.arpa", "\u{0}",
        "a\u{0}.b", "a.b\u{7F}", "api.agent.4294967295", "agent.example.0x7f000001", "127.0.0.01",
    ]

    /// Random text from bytes that matter to the rules, mostly short, sometimes near the length limits, sometimes
    /// with an `xn--` label first or a final dot.
    static func random(seed: UInt64) -> [UInt8] {
        var random = SeededRandom(seed: seed)
        if random.below(2) == 0 {
            return randomName(&random)
        }
        let pool: [UInt8] = Array("aaaaaabcxzAZnN0019--__....*:[] ".utf8) + [
            0,
            0x7F,
            0x80,
            0xC3,
            0xBC,
            0xFF,
            0x2F,
            0x40,
        ]
        let length = random.below(10) == 0 ? 240 + random.below(23) : random.below(25)
        var bytes = (0 ..< length).map { _ in pool[random.below(pool.count)] }
        if random.below(8) == 0 {
            bytes = Array("xn--".utf8) + bytes
        }
        if random.below(8) == 0 {
            bytes.append(UInt8(ascii: "."))
        }
        return bytes
    }

    /// A random name that is often usable: one to six labels of mixed case, digits, hyphens and underscores, some
    /// long, some in Punycode form.
    private static func randomName(_ random: inout SeededRandom) -> [UInt8] {
        let symbols = Array("abcxyzABCXYZ0129-_".utf8)
        var labels: [[UInt8]] = []
        for _ in 0 ..< 1 + random.below(6) {
            var label: [UInt8] = random.below(5) == 0 ? Array((random.below(2) == 0 ? "xn--" : "XN--").utf8) : []
            let size = random.below(10) == 0 ? 60 + random.below(6) : 1 + random.below(8)
            label += (0 ..< size).map { _ in symbols[random.below(symbols.count)] }
            labels.append(label)
        }
        var bytes = Array(labels.joined(separator: [UInt8(ascii: ".")]))
        if random.below(6) == 0 {
            bytes.append(UInt8(ascii: "."))
        }
        return bytes
    }
}

/// SplitMix64: a small generator whose output depends only on its seed.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }
}
