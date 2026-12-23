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
        "auth", "cookie", "credential", "csrf", "dpop", "jwt", "key", "otp", "pass", "pwd", "secret", "session",
        "signature", "token", "xsrf", "websocket-protocol",
    ]

    /// The longest name that is looked through. A longer one hides its value.
    static let limit = 64

    /// The words by the first of their bytes, so that most of a name's bytes are looked at once.
    private static let wordsByFirst: [[[UInt8]]] = {
        var sorted = [[[UInt8]]](repeating: [], count: 256)
        for word in words {
            let bytes = Array(word.utf8)
            sorted[Int(bytes[0])].append(bytes)
        }
        return sorted
    }()

    /// Whether what has this name is hidden. The case of its letters says nothing (RFC 9112 §5).
    static func isSecret(_ name: some Collection<UInt8>) -> Bool {
        guard name.count <= limit else { return true }
        let name = name.map(smallLetter)
        return name.indices.contains { start in
            wordsByFirst[Int(name[start])].contains { name[start...].starts(with: $0) }
        }
    }

    private static func smallLetter(_ byte: UInt8) -> UInt8 {
        (0x41 ... 0x5A).contains(byte) ? byte | 0x20 : byte
    }
}
