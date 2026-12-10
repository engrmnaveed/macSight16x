// SPDX-License-Identifier: Apache-2.0

/// Names a service of the knowledge base, such as `example-code-host`: 1 to 64 bytes of `a` to `z`, `0` to `9` and
/// `-`. It comes from the knowledge base file, never from a connection, and a released key is never given to another
/// service, since scopes and stored records keep it. The policy's `ServiceKey` follows the same rule.
public struct DestinationServiceKey: Sendable, Hashable {
    /// The key's text.
    public let rawValue: String

    /// Wraps text the reader has checked against the rule for keys.
    init(checked text: String) {
        rawValue = text
    }

    /// Compares the keys byte for byte, never as Unicode text.
    public static func == (lhs: DestinationServiceKey, rhs: DestinationServiceKey) -> Bool {
        lhs.rawValue.utf8.elementsEqual(rhs.rawValue.utf8)
    }

    /// Hashes the key's bytes.
    public func hash(into hasher: inout Hasher) {
        for byte in rawValue.utf8 {
            hasher.combine(byte)
        }
        // 0xFF never occurs in UTF-8, so it marks the end of one key among several.
        hasher.combine(UInt8(0xFF))
    }
}
