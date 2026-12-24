// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A version of macOS as the list of versions names it, or as this Mac has it: one to three numbers, "27", "26.4" or
/// "26.4.1".
///
/// What the list names came over the network, so it is untrusted: only text of exactly this shape becomes one.
public struct UpdateMacOS: Sendable, Hashable {
    /// The numbers with points between them, as they were given.
    public let text: String

    /// The longest number, in digits.
    private static let longestNumber = 3

    /// The version, or `nil` unless the text is one to three numbers of up to three ASCII digits with a point between
    /// them, and no number has a zero in front.
    public init?(_ text: String) {
        let numbers = text.unicodeScalars.split(separator: ".", omittingEmptySubsequences: false)
        guard (1 ... 3).contains(numbers.count), numbers.allSatisfy(Self.isNumber) else { return nil }
        self.text = text
    }

    /// The version that a Mac runs, as the system says it.
    public init(_ version: OperatingSystemVersion) {
        text = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// Whether this version came out before the other one. A number that is left out is a zero.
    public func isOlder(than other: Self) -> Bool {
        numbers.lexicographicallyPrecedes(other.numbers)
    }

    /// The three numbers. The text holds nothing but digits and points, so each part is one.
    private var numbers: [Int] {
        let given = text.split(separator: ".").compactMap { Int($0) }
        return given + Array(repeating: 0, count: max(0, 3 - given.count))
    }

    /// The version as the first of several, as people write it: "27" for "27.0".
    var asFirst: String {
        shortened(to: 1)
    }

    /// The version as the last of several: "26.0" for "26", since people take "26" for every 26 there is.
    var asLast: String {
        text.contains(".") ? shortened(to: 2) : "\(text).0"
    }

    /// The version without the zeros at its end, and with at least this many numbers.
    private func shortened(to count: Int) -> String {
        var numbers = text.split(separator: ".")
        while numbers.count > count, numbers.last == "0" {
            numbers.removeLast()
        }
        return numbers.joined(separator: ".")
    }

    private static func isNumber(_ digits: Substring.UnicodeScalarView) -> Bool {
        (1 ... longestNumber).contains(digits.count)
            && digits.allSatisfy { ("0" ... "9").contains($0) }
            && (digits.count == 1 || digits.first != "0")
    }
}

extension UpdateMacOS: Codable {
    /// Reads the text and refuses one of another shape.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let version = try Self(container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a version of macOS")
        }
        self = version
    }

    /// Writes the text alone.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
