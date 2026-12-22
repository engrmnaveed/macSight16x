// SPDX-License-Identifier: Apache-2.0

/// A block's options, planned and sized before any byte is copied: a code and a length of two bytes each, the
/// value, zero padding to four bytes, and the end-of-options marker after the last.
///
/// Planning refuses what a reader would refuse or read back differently: a value longer than 65,535 bytes, more than
/// `PcapngLimits.optionsPerBlock` options, and an option in `others` whose code the block writes from a field or that
/// repeats a code that may appear once. It leaves out an option the reader marked to be left out of rewrites: a custom
/// one that says not to copy it, or one of an obsolete packet that would mean something else in an enhanced one. A
/// value is held by reference, not copied, until `write` appends it.
struct OptionPlan {
    /// One option: a few bytes made here (a number, an address, an enterprise number), then the caller's bytes.
    private struct Entry {
        var code: UInt16
        var head: [UInt8]
        var body: PcapngBytes
    }

    let order: PcapngByteOrder
    private var entries: [Entry] = []
    /// The bytes the options take, padding included, without the marker.
    private var size = 0

    init(order: PcapngByteOrder) {
        self.order = order
    }

    /// The bytes the option list takes: the options and, if there is any, the marker.
    var byteCount: Int {
        entries.isEmpty ? 0 : size + 4
    }

    /// Adds an option of a few bytes made here, then `body`.
    mutating func add(_ code: UInt16, head: [UInt8] = [], body: PcapngBytes = []) throws(PcapngWriteError) {
        let length = head.count + body.count
        guard length <= Int(UInt16.max) else { throw .optionTooLong }
        guard entries.count < PcapngLimits.optionsPerBlock else { throw .tooManyOptions }
        entries.append(Entry(code: code, head: head, body: body))
        size += 4 + Self.padded(length)
    }

    /// Adds a number option `width` bytes wide in the section's byte order, if there is a number.
    mutating func number(_ code: UInt16, _ value: UInt64?, width: Int) throws(PcapngWriteError) {
        guard let value else { return }
        var head: [UInt8] = []
        order.append(value, width: width, to: &head)
        try add(code, head: head)
    }

    /// Adds a text option, if there is text: its bytes exactly as they are kept.
    mutating func text(_ code: UInt16, _ text: PcapngText?) throws(PcapngWriteError) {
        guard let text else { return }
        try add(code, body: text.bytes)
    }

    /// Adds the options every block may carry: comments, custom options, then the uninterpreted ones. It refuses
    /// one of those whose code is in `fields` or is shared by every block, or that repeats a code in `once`.
    mutating func common(_ options: CommonOptions, fields: Set<UInt16>, once: Set<UInt16>) throws(PcapngWriteError) {
        for comment in options.comments {
            try text(OptionCode.comment, comment)
        }
        for option in options.custom where !option.isLeftOutOfRewrites {
            var enterprise: [UInt8] = []
            order.append(UInt64(option.enterpriseNumber), width: 4, to: &enterprise)
            switch option.value {
            case let .text(text): try add(OptionCode.custom(option), head: enterprise, body: text.bytes)
            case let .binary(bytes): try add(OptionCode.custom(option), head: enterprise, body: bytes)
            }
        }
        var seen: Set<UInt16> = []
        for option in options.others where !option.isLeftOutOfRewrites {
            guard !OptionCode.common.contains(option.code), !fields.contains(option.code) else {
                throw .reservedOptionCode
            }
            if once.contains(option.code) {
                guard seen.insert(option.code).inserted else { throw .repeatedOption }
            }
            try add(option.code, body: option.value)
        }
    }

    /// Appends the options, and the marker if there is any option. A block with no options has no list at all.
    func write(into output: inout [UInt8]) {
        guard !entries.isEmpty else { return }
        for entry in entries {
            let length = entry.head.count + entry.body.count
            order.append(UInt64(entry.code), width: 2, to: &output)
            order.append(UInt64(length), width: 2, to: &output)
            output.append(contentsOf: entry.head)
            output.append(contentsOf: entry.body.untrusted)
            Self.pad(length, into: &output)
        }
        order.append(UInt64(OptionCode.endOfOptions), width: 2, to: &output)
        order.append(0, width: 2, to: &output)
    }

    /// A length rounded up to the next multiple of four.
    static func padded(_ length: Int) -> Int {
        (length + 3) & ~3
    }

    /// Zero bytes after a value of `length`, to the next multiple of four.
    static func pad(_ length: Int, into output: inout [UInt8]) {
        output.append(contentsOf: repeatElement(0, count: padded(length) - length))
    }
}
