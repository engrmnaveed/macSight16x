// SPDX-License-Identifier: Apache-2.0

/// Why written or typed text is not a host name: the first rule it breaks, in the order `HostName(written:)` checks
/// them. It carries nothing of the text.
public enum HostNameRefusal: Error, Sendable, Hashable, CaseIterable {
    /// The text is empty.
    case empty
    /// The text has a byte of 0x80 or above. Names are held as A-labels (`xn--…`) only; Unicode is never converted.
    case notASCII
    /// The text is longer than 253 bytes.
    case tooLong
    /// The text ends with a dot. Typed text may; its one final dot is dropped before it is read.
    case endsWithDot
    /// A label is empty: a dot first, or two in a row.
    case labelEmpty
    /// A label is longer than 63 bytes.
    case labelTooLong
    /// A label has a byte other than a lower-case letter, a digit or a hyphen: a capital, an underscore, a wildcard,
    /// a colon, a space.
    case byteNotAllowed
    /// A label starts or ends with a hyphen.
    case labelHyphenAtEdge
    /// The name has one label; a written name needs at least two.
    case oneLabel
    /// The last label starts with a digit, so the name could be read as an address.
    case lastLabelStartsWithDigit
}
