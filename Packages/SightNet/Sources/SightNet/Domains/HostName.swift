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
    /// - it reads as an address: its last label is all digits.
    public init?(_ observed: ObservedString) {
        guard !observed.isTruncated else { return nil }
        let text = observed.untrusted.utf8
        // A name and one final dot at most. Checked before the bytes are copied, so a long text costs nothing.
        guard text.count <= Self.maximumBytes + 1 else { return nil }
        var bytes = Array(text)
        if bytes.last == NameBytes.dot {
            bytes.removeLast()
        }
        guard !bytes.isEmpty, bytes.count <= Self.maximumBytes else { return nil }
        var labelLength = 0
        var lastLabelAllDigits = true
        for index in bytes.indices {
            let byte = bytes[index]
            if byte == NameBytes.dot {
                guard labelLength > 0 else { return nil }
                labelLength = 0
                lastLabelAllDigits = true
                continue
            }
            guard Self.isNameByte(byte) else { return nil }
            labelLength += 1
            guard labelLength <= Self.maximumLabelBytes else { return nil }
            lastLabelAllDigits = lastLabelAllDigits && NameBytes.isDigit(byte)
            bytes[index] = NameBytes.folded(byte)
        }
        // A name ends in a label that is not empty and not all digits: that is the end of an IPv4 address.
        guard labelLength > 0, !lastLabelAllDigits else { return nil }
        self.bytes = bytes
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
