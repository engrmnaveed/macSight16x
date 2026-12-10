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
        guard !bytes.isEmpty else { throw .nameEmpty }
        guard bytes.allSatisfy({ $0 < 0x80 }) else { throw .nameNotASCII }
        guard bytes.count <= maximumBytes else { throw .nameTooLong }
        guard bytes.last != PolicyText.dot else { throw .nameEndsWithDot }
        let labels = bytes.split(separator: PolicyText.dot, omittingEmptySubsequences: false)
        for label in labels {
            try check(label)
        }
        guard labels.count >= 2 else { throw .nameHasOneLabel }
        // A URL parser reads a last label that is a number, or `0x` and hex digits, as the end of an IPv4 address.
        // No top-level domain starts with a digit, so refusing that keeps every form of an address out.
        guard let lastLabel = labels.last, let start = lastLabel.first, !PolicyText.isDigit(start) else {
            throw .lastLabelStartsWithDigit
        }
        return bytes
    }

    /// Checks one label: 1 to 63 bytes of lower-case letters, digits and inner hyphens.
    private static func check(_ label: ArraySlice<UInt8>) throws(ModelRefusal) {
        guard let first = label.first, let last = label.last else { throw .labelEmpty }
        guard label.count <= maximumLabelBytes else { throw .labelTooLong }
        guard label.allSatisfy({ PolicyText.isLowerLetter($0) || PolicyText.isDigit($0) || $0 == PolicyText.hyphen })
        else { throw .nameByteNotAllowed }
        guard first != PolicyText.hyphen, last != PolicyText.hyphen else { throw .labelHyphenAtEdge }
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
