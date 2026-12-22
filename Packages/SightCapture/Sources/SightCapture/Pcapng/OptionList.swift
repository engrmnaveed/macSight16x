// SPDX-License-Identifier: Apache-2.0

/// Reads a block's option list: a code and a length of two bytes each, then the value padded to four bytes, until
/// the end-of-options marker or the end of the block.
enum OptionList {
    /// Reads the options from the cursor to its end. Each option goes to `field`, which returns false for a code it
    /// does not read into a field; comments, custom options and those go to `common`.
    ///
    /// It refuses an option that runs past the block, a marker with a length or with bytes after it, more than `most`
    /// options, and a second option of a code in `once`. A list with no marker ends with the block and is read as if
    /// it had one, as the specification asks. So the block is measured with the marker too: it is refused as too large
    /// if it has no room for the one it will be written back with.
    static func read(
        _ cursor: inout BlockCursor,
        once: Set<UInt16>,
        most: Int = PcapngLimits.optionsPerBlock,
        common: inout CommonOptions,
        field: (UInt16, inout BlockCursor) throws(PcapngReadError) -> Bool
    ) throws(PcapngReadError) {
        var count = 0
        // Every code that may appear once is below 64, so one bit each.
        var seen: UInt64 = 0
        while cursor.remaining > 0 {
            guard cursor.remaining >= 4 else { throw .optionOverrunsBlock }
            let code = try cursor.uint16()
            let length = try Int(cursor.uint16())
            if code == OptionCode.endOfOptions {
                try endOfOptions(length: length, left: cursor.remaining)
                return
            }
            let padded = (length + 3) & ~3
            guard padded <= cursor.remaining else { throw .optionOverrunsBlock }
            count += 1
            guard count <= most else { throw .tooManyOptions }
            if once.contains(code) {
                let bit: UInt64 = 1 << UInt64(code & 63)
                guard seen & bit == 0 else { throw .repeatedOption }
                seen |= bit
            }
            var value = try cursor.cursor(length, whenShort: .badOptionLength)
            try cursor.skip(padded - length)
            try place(code, &value, common: &common, field: field)
        }
        guard count == 0 || cursor.room >= OptionCode.endOfOptionsBytes else { throw .blockTooLarge }
    }

    /// A text option's value, kept as its bytes: the text is made from them when asked for (`PcapngText`).
    static func text(_ value: BlockCursor) -> PcapngText {
        PcapngText(bytes: PcapngBytes(Array(value.rest)))
    }

    /// The value's bytes, which must be exactly `count` long.
    static func exactly(_ count: Int, _ value: BlockCursor) throws(PcapngReadError) -> ArraySlice<UInt8> {
        guard value.remaining == count else { throw .badOptionLength }
        return value.rest
    }

    /// The value as one number `width` bytes wide, which must be its whole length.
    static func number(_ width: Int, _ value: inout BlockCursor) throws(PcapngReadError) -> UInt64 {
        guard value.remaining == width else { throw .badOptionLength }
        switch width {
        case 1: return try UInt64(value.uint8())
        case 4: return try UInt64(value.uint32())
        default: return try value.uint64()
        }
    }

    /// Refuses an end-of-options marker that has a length, or bytes after it in the block.
    private static func endOfOptions(length: Int, left: Int) throws(PcapngReadError) {
        guard length == 0 else { throw .badOptionLength }
        guard left == 0 else { throw .bytesAfterEndOfOptions }
    }

    /// Puts one option where it belongs: a comment or custom option in `common`, one of the block's own in its field,
    /// and any other in `common.others`.
    private static func place(
        _ code: UInt16,
        _ value: inout BlockCursor,
        common: inout CommonOptions,
        field: (UInt16, inout BlockCursor) throws(PcapngReadError) -> Bool
    ) throws(PcapngReadError) {
        switch code {
        case OptionCode.comment:
            common.comments.append(text(value))
        case OptionCode.customTextCopyable, OptionCode.customBinaryCopyable,
             OptionCode.customText, OptionCode.customBinary:
            try common.custom.append(custom(code: code, &value))
        default:
            if try !field(code, &value) {
                common.others.append(PcapngOption(code: code, value: PcapngBytes(Array(value.rest))))
            }
        }
    }

    /// A custom option: a private enterprise number of four bytes, then text or bytes.
    private static func custom(code: UInt16, _ value: inout BlockCursor) throws(PcapngReadError) -> PcapngCustomOption {
        // The value's cursor refuses a value of fewer than four bytes as a bad option length.
        let enterprise = try value.uint32()
        let isText = code == OptionCode.customTextCopyable || code == OptionCode.customText
        let isCopyable = code == OptionCode.customTextCopyable || code == OptionCode.customBinaryCopyable
        return PcapngCustomOption(
            enterpriseNumber: enterprise,
            isCopyable: isCopyable,
            value: isText ? .text(text(value)) : .binary(PcapngBytes(Array(value.rest))),
            fromFile: true
        )
    }
}
