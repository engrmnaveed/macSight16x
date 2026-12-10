// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The byte rules the policy model reads text by. Every rule reads bytes; none builds a pattern, and none compares
/// with `String ==`, which treats canonically equivalent text as equal (the Kelvin sign equals the letter `K`).
enum PolicyText {
    static let dot = UInt8(ascii: ".")
    static let hyphen = UInt8(ascii: "-")
    static let underscore = UInt8(ascii: "_")

    /// The longest key, in bytes, as for the registry's agent keys.
    static let keyBytes = 64

    static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
    }

    static func isUpperLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
    }

    /// The byte with an ASCII upper-case letter made lower case, and any other byte as it is.
    static func folded(_ byte: UInt8) -> UInt8 {
        isUpperLetter(byte) ? byte | 0x20 : byte
    }

    /// Whether two texts are the same bytes.
    static func same(_ first: String, _ second: String) -> Bool {
        first.utf8.elementsEqual(second.utf8)
    }

    /// A key: 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`, the registry's rule for agent keys.
    static func isKey(_ text: String) -> Bool {
        (1 ... keyBytes).contains(text.utf8.count)
            && text.utf8.allSatisfy { isLowerLetter($0) || isDigit($0) || $0 == hyphen }
    }

    /// Feeds a text's bytes to a hasher, ended by a byte UTF-8 never holds, so that two texts hashed one after the
    /// other cannot run together.
    static func hash(_ text: String, into hasher: inout Hasher) {
        for byte in text.utf8 {
            hasher.combine(byte)
        }
        hasher.combine(UInt8(0xFF))
    }

    /// Refuses an agent key that is not of the registry's form (`isKey`). Every type of the policy that holds an agent
    /// key checks it through here when it is made or decoded.
    static func check(_ key: AgentKey) throws(ModelRefusal) {
        // Written test-first: the check arrives in the next commit.
        _ = key
    }

    /// Whether two session roots are the same session: the same process, kind of rule and agent key, the key
    /// compared byte for byte.
    static func same(_ first: SessionRoot, _ second: SessionRoot) -> Bool {
        first.process == second.process && first.rule == second.rule
            && same(first.agent.rawValue, second.agent.rawValue)
    }

    /// Hashes a session root as `same` compares it.
    static func hash(_ root: SessionRoot, into hasher: inout Hasher) {
        hasher.combine(root.process)
        hasher.combine(root.rule)
        hash(root.agent.rawValue, into: &hasher)
    }
}
