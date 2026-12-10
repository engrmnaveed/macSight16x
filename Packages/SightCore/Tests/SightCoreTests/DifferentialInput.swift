// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The generated inputs: valid registry files and random values near every limit, those changed in small ways, and
/// hostile bytes.
enum DifferentialInput {
    static func make(seed: UInt64) -> (kind: String, bytes: [UInt8]) {
        var random = DifferentialRandom(state: seed)
        let roll = random.below(100)
        switch roll {
        case 0 ..< 15:
            return ("registry file", registryFile(&random))
        case 15 ..< 35:
            return ("value near the limits", JSONWriter.value(using: &random))
        case 35 ..< 94:
            return changed(roll, using: &random)
        default:
            return nearTheSize(&random)
        }
    }

    /// A registry file or a value near the limits, changed: a few bytes at a time, cut short, a stretch repeated or
    /// deep nesting put in; or random bytes.
    private static func changed(_ roll: Int, using random: inout DifferentialRandom) -> (String, [UInt8]) {
        var bytes = random.chance(50) ? registryFile(&random) : JSONWriter.value(using: &random)
        switch roll {
        case 35 ..< 70:
            for _ in 0 ..< 1 + random.below(4) {
                change(&bytes, using: &random)
            }
            return ("changed", bytes)
        case 70 ..< 78:
            return ("cut", Array(bytes.prefix(random.below(bytes.count + 1))))
        case 78 ..< 86:
            let start = random.below(bytes.count)
            let stretch = bytes[start ..< min(bytes.count, start + 1 + random.below(64))]
            for _ in 0 ..< 1 + random.below(8) {
                bytes.insert(contentsOf: stretch, at: start)
            }
            return ("repeated", bytes)
        case 86 ..< 91:
            let opener: [UInt8] = random.chance(50) ? Array("[".utf8) : Array("{\"a\":".utf8)
            let nest = (0 ..< 1 + random.below(random.chance(80) ? 12 : 20000)).flatMap { _ in
                random.chance(80) ? opener : Array("[{\"b\":".utf8)
            }
            bytes.insert(contentsOf: nest, at: random.below(bytes.count + 1))
            return ("deep", bytes)
        default:
            return ("random bytes", (0 ..< random.below(1024)).map { _ in alphabet[random.below(alphabet.count)] })
        }
    }

    /// A file within a few bytes of the registry's size limit, to either side.
    private static func nearTheSize(_ random: inout DifferentialRandom) -> (String, [UInt8]) {
        let size = FrozenRegistryLimits.fileBytes - 40 + random.below(80)
        if random.chance(50) {
            // White space after a value.
            let value = JSONWriter.value(using: &random)
            return ("near the size", value + [UInt8](repeating: 0x20, count: max(0, size - value.count)))
        }
        return ("near the size", Array("[\"".utf8) + [UInt8](repeating: alphabet[random.below(36)], count: size))
    }

    /// Bytes JSON is made of, and a few it is not, to draw from.
    static let alphabet = Array("{}[]\":,\\ \t\n0123456789-+.eEtrufalsn\"\"\"uABCDEFabcdef/VERIFY".utf8)
        + [0x00, 0x0D, 0x1F, 0x7F, 0x80, 0xBF, 0xC3, 0xA9, 0xED, 0xA0, 0xF0, 0x9F, 0xEF, 0xBB, 0xFF]

    /// Changes, removes or adds a byte or a short run at a random place, or puts in a piece that crosses a limit.
    static func change(_ bytes: inout [UInt8], using random: inout DifferentialRandom) {
        guard !bytes.isEmpty else {
            bytes = [alphabet[random.below(alphabet.count)]]
            return
        }
        let index = random.below(bytes.count)
        switch random.below(6) {
        case 0: bytes[index] = alphabet[random.below(alphabet.count)]
        case 1: bytes.remove(at: index)
        case 2: bytes.insert(alphabet[random.below(alphabet.count)], at: index)
        case 3: bytes.removeSubrange(index ..< min(bytes.count, index + 1 + random.below(8)))
        case 4: bytes[index] ^= UInt8(1) << UInt8(random.below(8))
        default: bytes.insert(contentsOf: pieces[random.below(pieces.count)], at: index)
        }
    }

    /// Pieces of text at or just past a limit, and other pieces worth trying in odd places.
    static let pieces: [[UInt8]] = {
        let limits = FrozenRegistryLimits.self
        let members: [String] = (0 ... limits.objectMembers).map { "\"k\($0)\":0" }
        let quote = "\""
        var texts: [String] = [
            quote + String(repeating: "a", count: limits.stringBytes) + quote,
            quote + String(repeating: "a", count: limits.stringBytes + 1) + quote,
            quote + String(repeating: "\\u00e9", count: limits.stringBytes / 2) + quote,
            quote + String(repeating: "é", count: limits.stringBytes / 2) + "a" + quote,
        ]
        texts += [
            String(repeating: "9", count: limits.numberBytes),
            String(repeating: "9", count: limits.numberBytes + 1),
            "-0.5e+" + String(repeating: "1", count: limits.numberBytes - 6),
        ]
        texts += [
            String(repeating: "[", count: limits.depth),
            String(repeating: "]", count: limits.depth),
            String(repeating: "{\"a\":", count: limits.depth),
            "{" + members.dropLast().joined(separator: ",") + "}",
            "{" + members.joined(separator: ",") + "}",
        ]
        texts += ["\"a\":1,\"\\u0061\":2,", "\"key\":", "\u{FEFF}", "\\ud83d\\ude00", "\\ud83d", "\\udc00", "\\u0000"]
        texts += ["1e999", "-0", "\r\n", "\u{0}", "/*", "//", "'", "NaN", "\u{A0}"]
        let notUTF8: [[UInt8]] = [[0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE2]]
        return texts.map { Array($0.utf8) } + notUTF8
    }()

    /// A registry file: an object of the registry's fields with a list of entries, as the registry writes them,
    /// sometimes with text at the limits.
    static func registryFile(_ random: inout DifferentialRandom) -> [UInt8] {
        let kinds = ["agent", "bot", "app"]
        let surfaces = ["cli", "desktop", "ide", "browser", "service"]
        let scopes = ["coding-agent", "model-only", "assistant-bot"]
        var entries: [String] = []
        for index in 0 ..< random.below(random.chance(90) ? 6 : 40) {
            var rules: [String] = []
            for rule in 0 ..< 1 + random.below(random.chance(90) ? 3 : 10) {
                if random.chance(60) {
                    rules.append(#"{"kind":"codeSignature","teamId":"EXAMPLETM\#(rule)","#
                        + #""signingId":"com.example.a\#(index).p\#(rule)"}"#)
                } else {
                    rules.append(#"{"kind":"executablePath","directory":"/opt/example/a\#(index)/bin","#
                        + #""name":"p\#(rule)"}"#)
                }
            }
            let hosts: [String] = (0 ..< random.below(4)).map { "\"api\($0).a\(index).example\"" }
            var name = "Example Agent \(index)"
            if random.chance(10) {
                // 254 to 258 bytes: either side of the string limit.
                name = String(repeating: "é", count: 127 + random.below(3))
            } else if random.chance(20) {
                name = "Exämple \\u00c5gent \u{1F600} \(index)"
            }
            let kind: String = kinds[random.below(3)]
            let surface: String = surfaces[random.below(5)]
            let sessionRoot: Bool = random.chance(50)
            let scope: String = scopes[random.below(3)]
            let match: String = rules.joined(separator: ",")
            let modelHosts: String = hosts.joined(separator: ",")
            entries.append("""
            {"key":"agent-\(index)","name":"\(name)","vendor":"Example Vendor","kind":"\(kind)",\
            "surface":"\(surface)","sessionRoot":\(sessionRoot),"match":[\(match)],\
            "modelHosts":[\(modelHosts)],"defaultScope":"\(scope)"}
            """)
        }
        let separator = random.chance(70) ? "," : ",\n    "
        let text = """
        {"schema":1,"kind":"agents","sequence":\(1 + random.below(99)),"updated":"2026-12-10",\
        "agents":[\(entries.joined(separator: separator))]}
        """
        return Array(text.utf8)
    }
}

/// Writes a random JSON value whose strings, numbers, objects and nesting fall at, just under or just over the
/// registry's limits, with escapes, characters of every UTF-8 length and white space between tokens.
struct JSONWriter {
    var random: DifferentialRandom
    var bytes: [UInt8] = []

    static func value(using random: inout DifferentialRandom) -> [UInt8] {
        var writer = JSONWriter(random: random)
        writer.value(depth: 0)
        random = writer.random
        return writer.bytes
    }

    private static let keys = ["a", "b", "key", "name", "kind", "\\u0061", "caf\u{E9}", "cafe\u{301}", ""]

    mutating func value(depth: Int) {
        space()
        let deepest = FrozenRegistryLimits.depth + 1
        switch random.below(depth >= deepest ? 4 : 10) {
        case 0: string()
        case 1: number()
        case 2: write(["true", "false", "null"][random.below(3)])
        case 3: string()
        case 4 ..< 7: object(depth: depth)
        default: array(depth: depth)
        }
        space()
    }

    private mutating func object(depth: Int) {
        write("{")
        // An object near the member limit gets plain members, so that the limit, not another refusal, decides it.
        let nearLimit = depth < 3 && random.chance(15)
        let count = nearLimit ? FrozenRegistryLimits.objectMembers - 1 + random.below(3) : memberCount(depth: depth)
        var used: [String] = []
        for index in 0 ..< count {
            if index > 0 {
                write(",")
            }
            space()
            let key = nearLimit ? "k\(index)" : key(index, after: used)
            used.append(key)
            write("\"" + key + "\"")
            space()
            write(":")
            if nearLimit {
                write(String(random.below(1000)))
            } else {
                value(depth: depth + 1)
            }
        }
        write("}")
    }

    /// A key, sometimes one used before, written another way, or at the string limit.
    private mutating func key(_ index: Int, after used: [String]) -> String {
        if random.chance(3), let earlier = used.randomElement(using: &random) {
            return earlier
        }
        if random.chance(2) {
            return String(repeating: "k", count: FrozenRegistryLimits.stringBytes - 1 + random.below(3))
        }
        return random.chance(85) ? "k\(index)" : Self.keys[random.below(Self.keys.count)]
    }

    private mutating func array(depth: Int) {
        write("[")
        let count = random.chance(70) ? random.below(4) : random.below(12)
        for index in 0 ..< (depth > 3 ? min(count, 1) : count) {
            if index > 0 {
                write(",")
            }
            value(depth: depth + 1)
        }
        write("]")
    }

    private mutating func memberCount(depth: Int) -> Int {
        depth > 3 ? random.below(2) : random.below(5)
    }

    private mutating func string() {
        let target = random.chance(15) ? FrozenRegistryLimits.stringBytes - 2 + random.below(5) : random.below(12)
        var length = 0
        var text: [UInt8] = [UInt8(ascii: "\"")]
        while length < target {
            switch random.below(12) {
            case 0:
                let escapes = ["\\\"", "\\\\", "\\/", "\\b", "\\f", "\\n", "\\r", "\\t"]
                text += Array(escapes[random.below(escapes.count)].utf8)
                length += 1
            case 1:
                let scalar = UInt32(random.below(0x800))
                text += Array(String(format: random.chance(50) ? "\\u%04x" : "\\u%04X", scalar).utf8)
                length += scalar < 0x80 ? 1 : 2
            case 2:
                text += Array("\\ud83d\\ude00".utf8)
                length += 4
            case 3:
                text += Array("é".utf8)
                length += 2
            case 4:
                text += Array("中".utf8)
                length += 3
            case 5:
                text += Array("😀".utf8)
                length += 4
            case 6:
                text += Array("\u{FEFF}".utf8)
                length += 3
            default:
                text.append(UInt8(ascii: "a") + UInt8(random.below(26)))
                length += 1
            }
        }
        text.append(UInt8(ascii: "\""))
        bytes += text
    }

    private mutating func number() {
        var text = random.chance(30) ? "-" : ""
        let long = random.chance(15)
        text += random.chance(20) ? "0" : String(1 + random.below(9))
        let digits = long ? FrozenRegistryLimits.numberBytes - 8 + random.below(6) : random.below(4)
        for _ in 0 ..< digits {
            text += String(random.below(10))
        }
        if random.chance(30) {
            text += "." + String(random.below(100))
        }
        if random.chance(20) {
            text += ["e", "E"][random.below(2)] + ["", "+", "-"][random.below(3)] + String(random.below(400))
        }
        write(text)
    }

    private mutating func space() {
        guard random.chance(20) else { return }
        let spaces = [" ", "\t", "\n", "\r", "  "]
        write(spaces[random.below(spaces.count)])
    }

    private mutating func write(_ text: String) {
        bytes += Array(text.utf8)
    }
}

/// A small, fast generator whose output depends only on its seed (SplitMix64).
struct DifferentialRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`, or 0 if `bound` is not above zero.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(max(1, bound)))
    }

    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }
}
