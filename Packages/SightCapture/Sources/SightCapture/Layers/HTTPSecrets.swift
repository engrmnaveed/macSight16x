// SPDX-License-Identifier: Apache-2.0

/// Decides what of an HTTP message is never shown, because it is a credential or may carry one.
///
/// Two rules, and both hide too much rather than too little. A header whose name holds one of a few words is hidden
/// whole. Any other text is shown up to its first `?` or `#`, or up to the user name of an address in it. What a rule
/// cannot know stays shown: a secret in a path, or in a header whose name says nothing.
enum HTTPSecrets {
    /// The words, in small letters. Among the headers they cover are `Authorization` and `Proxy-Authorization`
    /// (RFC 9110 §11), `Cookie` and `Set-Cookie` (RFC 6265 §4), and the many that carry a key or a token. The last is
    /// `Sec-WebSocket-Protocol`, which pages use to send a token because they can set no other header there.
    static let nameWords = [
        "auth", "cookie", "credential", "csrf", "dpop", "jwt", "key", "otp", "pass", "pwd", "secret", "session",
        "signature", "token", "xsrf", "websocket-protocol",
    ]

    /// The longest header name that is looked through. The value of a header with a longer one is hidden.
    static let nameLimit = 64

    /// The words' bytes by the first of them, so that most of a name's bytes are looked at once.
    private static let wordsByFirst: [[[UInt8]]] = {
        var words = [[[UInt8]]](repeating: [], count: 256)
        for word in nameWords {
            let bytes = Array(word.utf8)
            words[Int(bytes[0])].append(bytes)
        }
        return words
    }()

    /// Whether the value of a header of this name is hidden. The case of its letters says nothing (RFC 9112 §5).
    static func hidesValue(ofHeader name: ArraySlice<UInt8>) -> Bool {
        guard name.count <= nameLimit else { return true }
        let name = name.map { (0x41 ... 0x5A).contains($0) ? $0 | 0x20 : $0 }
        return name.indices.contains { start in
            wordsByFirst[Int(name[start])].contains { name[start...].starts(with: $0) }
        }
    }

    /// How many bytes of a target or a value may be shown, and what the rest is, if there is a rest.
    ///
    /// The user name of an address stands between `//` and `@`, before any `/`, `?` or `#` (RFC 3986 §3.2). A target or
    /// a `Host` may be such an address without the `//`: `startsWithAuthority`.
    static func shown(
        _ text: ArraySlice<UInt8>,
        startsWithAuthority: Bool = false
    ) -> (count: Int, rest: LayerFieldName.HTTP?) {
        // A structured field says no and yes with a question mark (RFC 8941 §3.3.6).
        if text.count == 2, text.elementsEqual(Array("?0".utf8)) || text.elementsEqual(Array("?1".utf8)) {
            return (2, nil)
        }
        var authority = startsWithAuthority ? text.startIndex : nil
        var previous: UInt8 = 0
        for (index, byte) in zip(text.indices, text) {
            switch byte {
            case UInt8(ascii: "?"), UInt8(ascii: "#"):
                return (index - text.startIndex, .query)
            case UInt8(ascii: "@"):
                if let authority {
                    return (authority - text.startIndex, .userInformation)
                }
            case UInt8(ascii: "/"):
                authority = previous == byte ? index + 1 : nil
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\""), UInt8(ascii: "<"), UInt8(ascii: ">"):
                authority = nil
            default:
                break
            }
            previous = byte
        }
        return (text.count, nil)
    }
}
