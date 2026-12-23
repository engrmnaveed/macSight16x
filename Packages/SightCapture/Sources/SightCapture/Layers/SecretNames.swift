// SPDX-License-Identifier: Apache-2.0

/// Decides by a name whether what it names is never shown, because it is a credential or may carry one: the value of an
/// HTTP header, or of a parameter in an address (`SecretSearch`).
///
/// The words are Sight's own choice, and they hide too much rather than too little. A name that says nothing of a
/// credential cannot be known here, and its value is shown.
enum SecretNames {
    /// The words that say so at any place in a name, in small letters. Among the headers they cover are `Authorization`
    /// and `Proxy-Authorization` (RFC 9110 §11), and `Cookie` and `Set-Cookie` (RFC 6265 §4). The last covers
    /// `Sec-WebSocket-Protocol`, as a precaution.
    static let words = [
        "auth", "bearer", "cookie", "credential", "csrf", "dpop", "jwt", "key", "otp", "pass", "pwd", "saml", "secret",
        "sessid", "session", "signature", "ticket", "token", "xsrf", "websocket-protocol",
    ]

    /// The words that say so only when no letter is beside them, because they are parts of many harmless names.
    static let wordsAlone = ["pin", "pw", "sid", "sig"]

    /// The longest name that is looked through. A longer one hides its value.
    static let limit = 64

    /// The two schemes that a value may start with, in any header, for a credential to follow (RFC 7617 and RFC 6750).
    static let schemes = ["basic", "bearer"]

    private struct Word {
        var bytes: [UInt8]
        var isAlone: Bool
    }

    /// The words by the first of their bytes, so that most of a name's bytes are looked at once.
    private static let wordsByFirst: [[Word]] = {
        var sorted = [[Word]](repeating: [], count: 256)
        for (list, isAlone) in [(words, false), (wordsAlone, true)] {
            for word in list {
                let bytes = Array(word.utf8)
                sorted[Int(bytes[0])].append(Word(bytes: bytes, isAlone: isAlone))
            }
        }
        return sorted
    }()

    /// Whether what has this name is hidden. The case of its letters says nothing (RFC 9112 §5).
    static func isSecret(_ name: some Collection<UInt8>) -> Bool {
        guard name.count <= limit else { return true }
        let name = name.map(smallLetter)
        return name.indices.contains { start in
            wordsByFirst[Int(name[start])].contains { word in
                guard name[start...].starts(with: word.bytes) else { return false }
                return !word.isAlone || isAlone(start ..< start + word.bytes.count, in: name)
            }
        }
    }

    /// Whether a value starts with one of the two schemes and has more after it, in the same line or in the next.
    /// `value` is the first line that has any of it, and `goesOn` says whether there is another.
    static func startsWithScheme(_ value: ArraySlice<UInt8>, goesOn: Bool) -> Bool {
        let word = value.prefix { !HTTPSyntax.isWhiteSpace($0) }
        return (goesOn || word.count < value.count) && schemes.contains { HTTPSyntax.isName(word, $0) }
    }

    private static func isAlone(_ place: Range<Int>, in name: [UInt8]) -> Bool {
        let before = place.lowerBound > 0 ? name[place.lowerBound - 1] : 0
        let after = place.upperBound < name.count ? name[place.upperBound] : 0
        return !isSmallLetter(before) && !isSmallLetter(after)
    }

    private static func smallLetter(_ byte: UInt8) -> UInt8 {
        (0x41 ... 0x5A).contains(byte) ? byte | 0x20 : byte
    }

    private static func isSmallLetter(_ byte: UInt8) -> Bool {
        (0x61 ... 0x7A).contains(byte)
    }
}
