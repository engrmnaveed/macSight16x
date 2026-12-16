// SPDX-License-Identifier: Apache-2.0

/// Why text is not an address or an address prefix: the first rule the reader finds broken. The reader checks the
/// length, then brackets anywhere, then a zone anywhere, then the address from the left, then the prefix length, so
/// the refusal is not always about the leftmost character: `x[` is `brackets`, `1.2.3.4:443%x` is `zone`. It carries
/// nothing of the text except, for `bitsPastPrefix`, the prefix the text was probably meant to be.
public enum AddressTextRefusal: Error, Sendable, Hashable {
    /// There is no text.
    case empty
    /// The text is longer than `AddressPrefix.maximumTextBytes`, longer than any address and length can be written.
    case tooLong
    /// The text is in brackets, as an address is written in a URL.
    case brackets
    /// The text names a zone (`%en0`): an interface on one Mac, not part of an address.
    case zone
    /// An IPv4 address is followed by a colon and digits, as a port is written (`203.0.113.7:443`).
    case port
    /// A part of an IPv4 address, or the prefix length, has a zero before its other digits. Some readers take such a
    /// part as octal, so it is never read at all.
    case leadingZero
    /// A part of an IPv4 address is over 255, or a group of an IPv6 address has more than four hex digits.
    case partOutOfRange
    /// The prefix length is over 32 for an IPv4 address, or over 128 for an IPv6 address.
    case lengthOutOfRange
    /// The address has a bit set past the prefix length (`203.0.113.7/24`). Carries the prefix with those bits
    /// cleared (`203.0.113.0/24`), to offer instead.
    case bitsPastPrefix(AddressPrefix)
    /// The text is not an address in any other way: a part missing, extra or empty, a character no address has.
    case notAnAddress
}
