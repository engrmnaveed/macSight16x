// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Appends a block's options: a code and a length of two bytes each, the value, zero padding to four bytes, and the
/// end-of-options marker after the last.
///
/// It refuses what a reader would refuse or read back differently: a value longer than 65,535 bytes, more than
/// `PcapngLimits.optionsPerBlock` options, text with a zero byte, and an option in `others` whose code the block
/// writes from a field or that repeats a code that may appear once.
struct OptionWriter {
    let order: PcapngByteOrder
    /// How many options have been written, not counting the marker.
    private var written = 0

    init(order: PcapngByteOrder) {
        self.order = order
    }

    /// Appends an option with this value.
    mutating func add(
        _ code: UInt16,
        _ value: some Collection<UInt8>,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        let length = value.count
        guard length <= Int(UInt16.max) else { throw .optionTooLong }
        try header(code, length: length, into: &output)
        output.append(contentsOf: value)
        Self.pad(length, into: &output)
    }

    /// Appends a number option `width` bytes wide in the section's byte order, if there is a number.
    mutating func number(
        _ code: UInt16,
        _ value: UInt64?,
        width: Int,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        guard let value else { return }
        try header(code, length: width, into: &output)
        order.append(value, width: width, to: &output)
        Self.pad(width, into: &output)
    }

    /// Appends a text option, if there is text.
    mutating func text(_ code: UInt16, _ text: ObservedString?, into output: inout [UInt8]) throws(PcapngWriteError) {
        guard let text else { return }
        try add(code, Self.bytes(of: text), into: &output)
    }

    /// Appends the options every block may carry: comments, custom options, then the uninterpreted ones, refusing
    /// one of those whose code is in `fields` or is shared by every block, or repeats a code in `once`.
    mutating func common(
        _ options: CommonOptions,
        fields: Set<UInt16>,
        once: Set<UInt16>,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        for comment in options.comments {
            try text(OptionCode.comment, comment, into: &output)
        }
        for option in options.custom {
            var value: [UInt8] = []
            order.append(UInt64(option.enterpriseNumber), width: 4, to: &value)
            switch option.value {
            case let .text(text): try value.append(contentsOf: Self.bytes(of: text))
            case let .binary(bytes): value.append(contentsOf: bytes)
            }
            try add(OptionCode.custom(option), value, into: &output)
        }
        var seen: Set<UInt16> = []
        for option in options.others {
            guard !OptionCode.common.contains(option.code), !fields.contains(option.code) else {
                throw .reservedOptionCode
            }
            if once.contains(option.code) {
                guard seen.insert(option.code).inserted else { throw .repeatedOption }
            }
            try add(option.code, option.value, into: &output)
        }
    }

    /// Appends the end-of-options marker if any option was written. A block with no options has no list at all.
    func finish(into output: inout [UInt8]) {
        guard written != 0 else { return }
        order.append(UInt64(OptionCode.endOfOptions), width: 2, to: &output)
        order.append(0, width: 2, to: &output)
    }

    private mutating func header(_ code: UInt16, length: Int, into output: inout [UInt8]) throws(PcapngWriteError) {
        written += 1
        guard written <= PcapngLimits.optionsPerBlock else { throw .tooManyOptions }
        order.append(UInt64(code), width: 2, to: &output)
        order.append(UInt64(length), width: 2, to: &output)
    }

    /// Zero bytes after a value of `length`, to the next multiple of four.
    static func pad(_ length: Int, into output: inout [UInt8]) {
        output.append(contentsOf: repeatElement(0, count: (4 - length % 4) % 4))
    }

    /// The text's UTF-8 bytes, which must not include a zero.
    private static func bytes(of text: ObservedString) throws(PcapngWriteError) -> String.UTF8View {
        let bytes = text.untrusted.utf8
        guard !bytes.contains(0) else { throw .zeroInText }
        return bytes
    }
}
