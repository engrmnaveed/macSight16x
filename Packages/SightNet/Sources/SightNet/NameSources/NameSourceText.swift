// SPDX-License-Identifier: Apache-2.0

/// The name rule both parsers apply before a name leaves them.
///
/// A name is given out only if every byte is an ASCII letter, digit, hyphen or underscore, with dots between
/// labels; no label is empty or longer than 63 bytes, and the name is no longer than 253 bytes without a final dot
/// (`NameSourceLimits`). ASCII letters are lowercased and nothing else is changed: a name with any other byte is
/// not usable, and is counted by the caller, never escaped or repaired. What the name means, and every further
/// normalization, belongs to the layer that matches names.
enum NameSourceText {
    static let dot = UInt8(ascii: ".")

    /// The byte with an ASCII capital letter made small, and every other byte as it is.
    static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
    }

    /// Whether a lowercased byte may be part of a label.
    static func isNameByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "0") ... UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "_"):
            true
        default:
            false
        }
    }

    /// The host name written as dotted text in `text`, lowercased, if it follows the name rule. A final dot is
    /// kept as sent, though RFC 6066 §3 writes host names without one; the layer that compares names drops one.
    static func hostName(_ text: Span<UInt8>) -> [UInt8]? {
        var end = text.count
        if end > 0, text[end - 1] == dot {
            end -= 1
        }
        guard end > 0, end <= NameSourceLimits.nameTextBytes else { return nil }
        var name: [UInt8] = []
        name.reserveCapacity(text.count)
        var labelBytes = 0
        for index in 0 ..< end {
            let byte = lowercased(text[index])
            if byte == dot {
                guard labelBytes > 0 else { return nil }
                labelBytes = 0
            } else {
                guard isNameByte(byte), labelBytes < NameSourceLimits.labelBytes else { return nil }
                labelBytes += 1
            }
            name.append(byte)
        }
        guard labelBytes > 0 else { return nil }
        if end < text.count {
            name.append(dot)
        }
        return name
    }
}
