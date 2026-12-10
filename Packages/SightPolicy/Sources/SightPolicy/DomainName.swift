// SPDX-License-Identifier: Apache-2.0

/// A domain or host name as policy holds it: canonical A-labels, compared byte for byte.
///
/// Lower-case labels of letters, digits and inner hyphens, 1 to 63 bytes each; at least two labels; at most 253
/// bytes; a last label that does not start with a digit, so it cannot be read as the end of an address. No wildcard,
/// port, underscore or final dot. Internationalized names are held only as their A-labels (`xn--…`): Unicode is
/// refused, never converted.
///
/// It is made only by parsing: typed text, the knowledge base and the registry all go through `init(_:)` or
/// `init(typed:)`, and decoding does too.
public struct DomainName: Sendable, Hashable, Codable {
    /// The most bytes a name may have.
    public static let maximumBytes = 253

    /// The most bytes one label may have.
    public static let maximumLabelBytes = 63

    /// The name's bytes: ASCII, canonical.
    let bytes: [UInt8]

    /// The name as text.
    public var text: String {
        // Every byte is ASCII, so each is one scalar.
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }

    /// Reads a name that must already be canonical: the form the knowledge base, the registry and stored policy use.
    public init(_ text: String) throws(ModelRefusal) {
        bytes = try Self.parse(Array(text.utf8))
    }

    /// Reads a name a person typed: ASCII upper-case letters are made lower case and one final dot is dropped, then
    /// the name must be canonical. Nothing else is changed; Unicode is refused, not converted.
    public init(typed text: String) throws(ModelRefusal) {
        var bytes = text.utf8.map(PolicyText.folded)
        if bytes.count > 1, bytes.last == PolicyText.dot {
            bytes.removeLast()
        }
        self.bytes = try Self.parse(bytes)
    }

    /// Checks canonical bytes and returns them, or throws the first rule they break.
    private static func parse(_ bytes: [UInt8]) throws(ModelRefusal) -> [UInt8] {
        // Written test-first: the rules arrive in the next commit.
        bytes
    }

    /// Decodes a name from its text, refusing text that is not canonical.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(container.decode(String.self))
    }

    /// Encodes the name as its text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

extension DomainName: CustomStringConvertible {
    /// The name as text. Every byte has passed the parser.
    public var description: String {
        text
    }
}
