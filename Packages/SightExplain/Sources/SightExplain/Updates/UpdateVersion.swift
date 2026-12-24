// SPDX-License-Identifier: Apache-2.0

/// A version of Sight as people read it: three numbers, "1.0.1".
///
/// It comes from the app's own Info.plist or from the list of versions, a file and the network, so it is untrusted:
/// only text of exactly this shape becomes a version. It names a release and is no quantity, so it does not go through
/// a number formatter, and it says nothing about which release is newer (`UpdateRelease.isNewer(than:)`).
public struct UpdateVersion: Sendable, Hashable {
    /// The three numbers with points between them, as they were given.
    public let text: String

    /// The longest number in a version, in digits.
    private static let longestNumber = 4

    /// The version, or `nil` unless the text is three numbers of up to four ASCII digits with a point between them, and
    /// no number has a zero in front.
    public init?(_ text: String) {
        let numbers = text.unicodeScalars.split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count == 3, numbers.allSatisfy(Self.isNumber) else { return nil }
        self.text = text
    }

    private static func isNumber(_ digits: Substring.UnicodeScalarView) -> Bool {
        (1 ... longestNumber).contains(digits.count)
            && digits.allSatisfy { ("0" ... "9").contains($0) }
            && (digits.count == 1 || digits.first != "0")
    }
}

extension UpdateVersion: Codable {
    /// Reads the text and refuses one of another shape.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let version = try Self(container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a version of three numbers")
        }
        self = version
    }

    /// Writes the text alone.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
