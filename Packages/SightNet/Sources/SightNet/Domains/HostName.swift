// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A host name a provider observed, once it has passed the rules that let it be looked up (destinations.md §2).
///
/// It is made only from an `ObservedString`. Observed text that breaks any rule is not a host name at all: it is
/// never looked up, never repaired and never guessed at.
///
/// Its bytes are the observed bytes with ASCII capitals made lower case and one final dot dropped. It is still
/// untrusted text: it is reached only through `untrusted`, and printing it gives a placeholder.
public struct HostName: Sendable, Hashable {
    /// The most bytes a host name may have once one final dot is dropped.
    public static let maximumBytes = 253

    /// The most bytes one label may have.
    public static let maximumLabelBytes = 63

    /// The most labels a host name can have. It follows from the two limits above: 127 one-byte labels and the 126
    /// dots between them are 253 bytes.
    public static let maximumLabels = 127

    /// The bytes compared: ASCII, lower case, no final dot.
    let bytes: [UInt8]

    /// Checks observed text and keeps it for lookups, or returns `nil` if it is not a host name. It is not one if:
    ///
    /// - it was cut;
    /// - it has a byte of 0x80 or above, so nothing is folded: not a Cyrillic letter, the dotless i, the Kelvin sign
    ///   or a full-width dot;
    /// - it is over 253 bytes once one final dot is dropped;
    /// - it has an empty label, or a label over 63 bytes;
    /// - it has a byte other than letters, digits, `-` and `_`, besides the dots between labels: a space, NUL, `:`,
    ///   `/`, `@`, `%`, `\`, `*` or `[`;
    /// - it reads as an address: its last label starts with a digit. That covers `203.0.113.7`, `0x7f000001`,
    ///   `1.2.3.0x4` and `1e1`, and is the same rule as policy's `ObservedName` and `DomainName`.
    public init?(_ observed: ObservedString) {
        guard !observed.isTruncated else { return nil }
        let text = observed.untrusted.utf8
        // A name and one final dot at most. Checked before the bytes are copied, so a long text costs nothing.
        guard text.count <= Self.maximumBytes + 1 else { return nil }
        var bytes = Array(text)
        if bytes.last == NameBytes.dot {
            bytes.removeLast()
        }
        guard !bytes.isEmpty, bytes.count <= Self.maximumBytes, Self.checkAndFold(&bytes) else { return nil }
        self.bytes = bytes
    }

    /// Checks each label and folds its ASCII capitals in place. Returns `false` if a label is empty, too long or has
    /// a byte that is not allowed, or if the last label reads as the end of an address.
    private static func checkAndFold(_ bytes: inout [UInt8]) -> Bool {
        var labelLength = 0
        var lastLabelStartsWithDigit = false
        for index in bytes.indices {
            let byte = bytes[index]
            if byte == NameBytes.dot {
                guard labelLength > 0 else { return false }
                labelLength = 0
                continue
            }
            guard isNameByte(byte) else { return false }
            if labelLength == 0 {
                lastLabelStartsWithDigit = NameBytes.isDigit(byte)
            }
            labelLength += 1
            guard labelLength <= maximumLabelBytes else { return false }
            bytes[index] = NameBytes.folded(byte)
        }
        // A name ends in a label that is not empty and does not start with a digit. A URL parser reads a last label
        // that is a number, or `0x` and hex digits, as the end of an IPv4 address, and no top-level domain starts
        // with a digit.
        return labelLength > 0 && !lastLabelStartsWithDigit
    }

    /// Wraps bytes already known to follow every rule above, such as a suffix of another host name.
    init(checkedBytes: [UInt8]) {
        bytes = checkedBytes
    }

    /// An ASCII letter, digit, `-` or `_`. Every byte of 0x80 or above is refused here.
    private static func isNameByte(_ byte: UInt8) -> Bool {
        NameBytes.isLowerLetter(byte) || NameBytes.isUpperLetter(byte) || NameBytes.isDigit(byte)
            || byte == NameBytes.hyphen || byte == NameBytes.underscore
    }

    /// The number of labels.
    public var labelCount: Int {
        bytes.count { $0 == NameBytes.dot } + 1
    }

    /// The name as text. Untrusted: it came from outside the product, so never build a command, a query, a path, a
    /// pattern or a prompt from it, and never log it in the clear.
    public var untrusted: String {
        // Every byte is ASCII, so each is one scalar.
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }
}

extension HostName: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The name is never printed.
    public var description: String {
        "<host name>"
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
