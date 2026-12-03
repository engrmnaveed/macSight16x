// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// Text read from another process, the network or a file: a host name, a process name, a path.
///
/// It is untrusted. Never build a command, a query, a path, a pattern or a prompt from it. Printing or
/// interpolating an `ObservedString` gives a fixed placeholder, never the text.
public struct ObservedString: Sendable, Hashable {
    /// The most text kept, in UTF-8 bytes. Longer text is cut and marked.
    public static let byteLimit = 4096

    /// The text as observed, cut to `byteLimit`. Untrusted.
    public let untrusted: String

    /// Whether the observed text was longer than `byteLimit` and was cut.
    public let isTruncated: Bool

    /// Wraps observed text, cutting it between characters if it is longer than `byteLimit`.
    public init(_ text: String) {
        self.init(text, alreadyTruncated: false)
    }

    private init(_ text: String, alreadyTruncated: Bool) {
        guard text.utf8.count > Self.byteLimit else {
            untrusted = text
            isTruncated = alreadyTruncated
            return
        }
        var kept = String.UnicodeScalarView()
        var size = 0
        for scalar in text.unicodeScalars {
            let width = UTF8.width(scalar)
            if size + width > Self.byteLimit {
                break
            }
            kept.append(scalar)
            size += width
        }
        untrusted = String(kept)
        isTruncated = true
    }
}

extension ObservedString: Codable {
    private enum CodingKeys: String, CodingKey {
        case text
        case truncated
    }

    /// Decodes the text, cutting it again if it is longer than `byteLimit`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let text = try container.decode(String.self, forKey: .text)
        let truncated = try container.decode(Bool.self, forKey: .truncated)
        self.init(text, alreadyTruncated: truncated)
    }

    /// Encodes the text and whether it was cut.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(untrusted, forKey: .text)
        try container.encode(isTruncated, forKey: .truncated)
    }
}

extension ObservedString: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The text is never printed.
    public var description: String {
        "<observed text>"
    }

    /// A fixed placeholder. The text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a record does not print the text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
