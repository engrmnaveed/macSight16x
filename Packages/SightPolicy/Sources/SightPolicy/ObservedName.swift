// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A host name a provider observed, once it has passed the rules that let it be matched (policy-engine §3.1).
///
/// It is made only from an `ObservedString`; there is no way to make one from a `String`. Observed text that breaks
/// any rule is no name at all: it matches no name entry, only address entries.
///
/// Its bytes are the observed bytes with ASCII letters made lower case and one final dot dropped. They are never
/// printed: its description is a placeholder, as for `ObservedString`.
public struct ObservedName: Sendable, Hashable {
    /// The bytes compared: ASCII, lower case, no final dot.
    let bytes: [UInt8]

    /// The most bytes a name may have once one final dot is dropped.
    public static let maximumBytes = 253

    /// The most bytes one label may have.
    public static let maximumLabelBytes = 63

    /// Checks observed text and keeps it for matching, or returns `nil` if it is no name. It is no name if:
    ///
    /// - it was cut;
    /// - it has a byte of 0x80 or above;
    /// - it is over 253 bytes once one final dot is dropped;
    /// - it has an empty label, or a label over 63 bytes;
    /// - it has a byte other than letters, digits, `-` and `_`, besides the dots between labels;
    /// - it reads as an address: its last label starts with a digit, as `DomainName` refuses. That covers
    ///   `203.0.113.7`, `0x7f000001` and `1.2.3.0x4`; a colon is already refused above.
    public init?(_ observed: ObservedString) {
        guard !observed.isTruncated else { return nil }
        var bytes = Array(observed.untrusted.utf8)
        if bytes.last == PolicyText.dot {
            bytes.removeLast()
        }
        guard !bytes.isEmpty, bytes.count <= Self.maximumBytes else { return nil }
        var labelLength = 0
        var lastLabelStartsWithDigit = false
        for index in bytes.indices {
            let byte = bytes[index]
            if byte == PolicyText.dot {
                guard labelLength > 0 else { return nil }
                labelLength = 0
                continue
            }
            guard byte < 0x80, Self.isNameByte(byte) else { return nil }
            if labelLength == 0 {
                lastLabelStartsWithDigit = PolicyText.isDigit(byte)
            }
            labelLength += 1
            guard labelLength <= Self.maximumLabelBytes else { return nil }
            bytes[index] = PolicyText.folded(byte)
        }
        guard labelLength > 0, !lastLabelStartsWithDigit else { return nil }
        self.bytes = bytes
    }

    private static func isNameByte(_ byte: UInt8) -> Bool {
        PolicyText.isLowerLetter(byte) || PolicyText.isUpperLetter(byte) || PolicyText.isDigit(byte)
            || byte == PolicyText.hyphen || byte == PolicyText.underscore
    }

    /// Whether the name is `domain` or a name under it: equal, or ending in a dot followed by `domain`, byte for
    /// byte. Walks from the end and allocates nothing.
    func isWithin(_ domain: DomainName) -> Bool {
        let name = bytes
        let suffix = domain.bytes
        guard name.count >= suffix.count else { return false }
        var nameIndex = name.count
        var suffixIndex = suffix.count
        while suffixIndex > 0 {
            nameIndex -= 1
            suffixIndex -= 1
            guard name[nameIndex] == suffix[suffixIndex] else { return false }
        }
        return nameIndex == 0 || name[nameIndex - 1] == PolicyText.dot
    }

    /// Whether the name is exactly `host`, byte for byte.
    func isExactly(_ host: DomainName) -> Bool {
        bytes.count == host.bytes.count && isWithin(host)
    }
}

extension ObservedName: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The name is never printed.
    public var description: String {
        "<observed name>"
    }

    /// A fixed placeholder. The name is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the name.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
