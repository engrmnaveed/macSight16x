// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The bytes one layer has: where they start, where the ones that are here end, and where they end on the wire.
struct Stretch {
    var start: Int
    /// The index just past the last byte that is here.
    var end: Int
    /// The index just past the last byte the layer has, never before `end`; `nil` when nothing says.
    var wireEnd: Int?
}

/// The rest of a text that is not shown: where it starts, and the field it is.
struct HiddenRest {
    var start: Int
    var name: LayerFieldName
}

/// Why the reading of a layer stopped before its end.
enum LayerStop: Error {
    /// The bytes it needs exist and are not here.
    case cutShort
    /// The layer breaks its format.
    case malformed(LayerMalformation)

    var condition: LayerCondition {
        switch self {
        case .cutShort: .cutShort
        case let .malformed(reason): .malformed(reason)
        }
    }
}

/// Reads the fields of one layer in order, most significant byte first, and records each with its bytes.
///
/// Every read first checks that its bytes are there. When they are not, it says which it is: bytes that the layer has
/// and that are not here (`cutShort`), or bytes the layer does not have (`malformed`). A field is recorded as soon as
/// it is read, so a layer that stops keeps what it had. No sum here can overflow: a length read from a packet is at
/// most 32 bits wide times 8, and an index is at most the packet's size.
struct FieldReader {
    /// The bytes of a number read whole, whose bits are then recorded as fields one by one.
    struct Word {
        var value: UInt64
        var start: Int
        var width: Int
    }

    private let bytes: [UInt8]
    /// The index of the next byte to read.
    private(set) var offset: Int
    /// The layer's own bytes. A layer that states its length makes them fewer (`setLength`).
    private(set) var layer: Stretch
    /// What may be read now: the layer's bytes, or those of one header in it.
    private var limit: Stretch
    private(set) var fields: [LayerField] = []
    /// Whether the bytes of this layer that are not read may hold a secret, and are recorded as hidden.
    var hidesUnread = false

    init(bytes: [UInt8], stretch: Stretch) {
        self.bytes = bytes
        offset = stretch.start
        layer = stretch
        limit = stretch
    }

    /// The bytes from here to the end of what may be read: what the layer carries, once its header is read.
    var rest: Stretch {
        Stretch(start: offset, end: limit.end, wireEnd: limit.wireEnd)
    }

    /// Those of the bytes from here on that are here, to look at before they are read.
    var ahead: ArraySlice<UInt8> {
        bytes[offset ..< limit.end]
    }

    // MARK: Lengths

    /// Takes the layer's length, counted from its start, as the layer states it. Refuses one that ends before what
    /// has been read or after what there is on the wire.
    mutating func setLength(_ length: Int) throws(LayerStop) {
        let end = layer.start + length
        guard end >= offset, end <= layer.wireEnd ?? .max else { throw .malformed(.length) }
        layer = Stretch(start: layer.start, end: min(layer.end, end), wireEnd: end)
        limit = layer
    }

    /// Where a header that starts at `start` and states its length ends. Refuses one that ends before what has been
    /// read of it or after what there is on the wire.
    func headerEnd(_ length: Int, from start: Int) throws(LayerStop) -> Int {
        let end = start + length
        guard end >= offset, end <= limit.wireEnd ?? .max else { throw .malformed(.headerLength) }
        return end
    }

    /// Says that the bytes after this may go on past what is here, though nothing says how far: the rest of a packet
    /// is in later fragments.
    mutating func openEnd() {
        limit.wireEnd = nil
    }

    /// Refuses an option whose length is less than its fixed part, or takes it past the end of the options.
    func requireOption(_ count: Int) throws(LayerStop) {
        guard count >= 0, offset + count <= limit.wireEnd ?? .max else { throw .malformed(.optionLength) }
    }

    /// Checks that the next `count` bytes are here.
    func require(_ count: Int) throws(LayerStop) {
        let needed = offset + count
        guard needed > limit.end else { return }
        throw needed <= limit.wireEnd ?? .max ? .cutShort : .malformed(.endsInside)
    }

    // MARK: Whole fields

    /// A number `width` bytes wide, at most eight.
    @discardableResult
    mutating func number(_ width: Int, _ name: LayerFieldName) throws(LayerStop) -> UInt64 {
        let word = try word(width)
        fields.append(LayerField(name, word.start ..< offset, value: .number(word.value)))
        return word.value
    }

    /// A length or an offset, written in units of `unit` bytes and counting from `base`.
    mutating func size(
        _ width: Int,
        _ name: LayerFieldName,
        unit: Int = 1,
        base: Int = 0
    ) throws(LayerStop) -> Int {
        let word = try word(width)
        let size = Int(word.value) * unit + base
        fields.append(LayerField(name, word.start ..< offset, value: .size(bytes: size, written: word.value)))
        return size
    }

    /// An IPv4 or IPv6 address.
    mutating func address(_ family: InternetAddress.Family, _ name: LayerFieldName) throws(LayerStop) {
        let start = offset
        let address: InternetAddress
        switch family {
        case .ipv4:
            let value = try word(4).value
            address = .ipv4(
                UInt8(truncatingIfNeeded: value >> 24),
                UInt8(truncatingIfNeeded: value >> 16),
                UInt8(truncatingIfNeeded: value >> 8),
                UInt8(truncatingIfNeeded: value)
            )
        case .ipv6:
            // Both halves or neither, so that a cut address leaves no part of itself read.
            try require(16)
            address = try .ipv6(high: word(8).value, low: word(8).value)
        }
        fields.append(LayerField(name, start ..< offset, value: .address(address)))
    }

    /// A hardware address of six bytes.
    mutating func hardwareAddress(_ name: LayerFieldName) throws(LayerStop) {
        let word = try word(6)
        let address = HardwareAddress(value: word.value)
        fields.append(LayerField(name, word.start ..< offset, value: .hardwareAddress(address)))
    }

    /// The next `count` bytes, as bytes, or as hidden. Records nothing when there are none.
    mutating func bytes(_ count: Int, _ name: LayerFieldName, isHidden: Bool = false) throws(LayerStop) {
        try require(count)
        guard count > 0 else { return }
        fields.append(LayerField(name, offset ..< offset + count, value: isHidden ? .hidden : .bytes))
        offset += count
    }

    /// The next `count` bytes, as text. Records nothing when there are none.
    mutating func text(_ count: Int, _ name: LayerFieldName) throws(LayerStop) {
        try require(count)
        guard count > 0 else { return }
        // One byte past the most that is kept, so that longer text is marked as cut. What is not UTF-8 is replaced and
        // never refused, which never makes text shorter.
        let kept = bytes[offset ..< offset + min(count, ObservedString.byteLimit + 1)]
        // swiftlint:disable:next optional_data_string_conversion
        let text = String(decoding: kept, as: UTF8.self)
        fields.append(LayerField(name, offset ..< offset + count, value: .text(ObservedString(text))))
        offset += count
    }

    /// The bytes up to `end`, which are here, as text up to where `hidden` starts and as hidden from there on.
    mutating func text(until end: Int, _ name: LayerFieldName, hidden: HiddenRest?) throws(LayerStop) {
        let shownEnd = min(max(hidden?.start ?? end, offset), end)
        try text(shownEnd - offset, name)
        if let hidden {
            try bytes(end - offset, hidden.name, isHidden: true)
        }
    }

    /// The next two bytes as a number, not read yet.
    func peekUInt16() throws(LayerStop) -> UInt64 {
        try require(2)
        return UInt64(bytes[offset]) << 8 | UInt64(bytes[offset + 1])
    }

    // MARK: Fields of bits

    /// The next `width` bytes as one number, at most eight, for the bits in it. The caller records every bit.
    mutating func word(_ width: Int) throws(LayerStop) -> Word {
        try require(width)
        var value: UInt64 = 0
        for index in offset ..< offset + width {
            value = value << 8 | UInt64(bytes[index])
        }
        defer { offset += width }
        return Word(value: value, start: offset, width: width)
    }

    /// The bits of `word` in `bits`, counted from its most significant.
    private func value(_ bits: Range<Int>, of word: Word) -> UInt64 {
        (word.value >> UInt64(word.width * 8 - bits.upperBound)) & ((1 << UInt64(bits.count)) - 1)
    }

    private mutating func append(_ name: LayerFieldName, _ bits: Range<Int>, of word: Word, _ value: LayerFieldValue) {
        let first = bits.lowerBound / 8
        let last = (bits.upperBound - 1) / 8
        let shift = first * 8
        fields.append(LayerField(
            name,
            word.start + first ..< word.start + last + 1,
            bits: bits.lowerBound - shift ..< bits.upperBound - shift,
            value: value
        ))
    }

    /// Records some bits of a word as a number.
    @discardableResult
    mutating func number(_ word: Word, _ bits: Range<Int>, _ name: LayerFieldName) -> UInt64 {
        let number = value(bits, of: word)
        append(name, bits, of: word, .number(number))
        return number
    }

    /// Records some bits of a word as a length or an offset, written in units of `unit` bytes.
    mutating func size(_ word: Word, _ bits: Range<Int>, _ name: LayerFieldName, unit: Int) -> Int {
        let written = value(bits, of: word)
        let size = Int(written) * unit
        append(name, bits, of: word, .size(bytes: size, written: written))
        return size
    }

    /// Records one bit of a word.
    @discardableResult
    mutating func flag(_ word: Word, _ bit: Int, _ name: LayerFieldName) -> Bool {
        let isSet = value(bit ..< bit + 1, of: word) == 1
        append(name, bit ..< bit + 1, of: word, .flag(isSet))
        return isSet
    }

    /// Records consecutive bits of a word as one group of flags.
    mutating func flags(_ word: Word, from first: Int, _ name: LayerFieldName, _ names: [LayerFieldName]) {
        let mark = fields.count
        for (index, flag) in names.enumerated() {
            self.flag(word, first + index, flag)
        }
        let parts = Array(fields[mark...])
        fields.removeSubrange(mark...)
        append(name, first ..< first + names.count, of: word, .group)
        let group = fields.removeLast()
        fields.append(LayerField(name, group.range, bits: group.bits, value: .group, parts: parts))
    }

    // MARK: Groups and options

    /// Records what `body` reads as one field with parts, whether or not it stops.
    mutating func group<Result>(
        _ name: LayerFieldName,
        _ body: (inout FieldReader) throws(LayerStop) -> Result
    ) throws(LayerStop) -> Result {
        let mark = fields.count
        let start = offset
        defer {
            if fields.count > mark {
                let parts = Array(fields[mark...])
                fields.removeSubrange(mark...)
                fields.append(LayerField(name, start ..< offset, value: .group, parts: parts))
            }
        }
        return try body(&self)
    }

    /// Reads with `body` as if the bytes ended at `end`, which is not past what there is on the wire, or as they are
    /// when it is `nil`.
    private mutating func within<Result>(
        _ end: Int?,
        _ body: (inout FieldReader) throws(LayerStop) -> Result
    ) throws(LayerStop) -> Result {
        let outer = limit
        if let end {
            limit = Stretch(start: outer.start, end: min(outer.end, end), wireEnd: end)
        }
        defer { limit = outer }
        return try body(&self)
    }

    /// Reads options up to `end`. Each is a group named `name`, until `one` returns false for the option that ends the
    /// list. Each takes one from `budget`; with none left, the rest are recorded as `notRead`. `one` reads at least the
    /// option's first byte, or stops. Returns whether the list was read to its end.
    ///
    /// Without an `end`, nothing here says where the options end: they go on in a later fragment. They are read as far
    /// as there are bytes, and then the layer is cut short.
    @discardableResult
    mutating func options(
        until end: Int?,
        _ name: LayerFieldName,
        notRead: LayerFieldName,
        budget: inout Int,
        _ one: (inout FieldReader) throws(LayerStop) -> Bool
    ) throws(LayerStop) -> Bool {
        let isWhole = try within(end) { reader throws(LayerStop) in
            let end = end ?? reader.limit.end
            while reader.offset < end {
                guard budget > 0 else {
                    try reader.bytes(end - reader.offset, notRead, isHidden: reader.hidesUnread)
                    return false
                }
                budget -= 1
                guard try reader.group(name, one) else { return true }
            }
            return true
        }
        guard end != nil else { throw .cutShort }
        return isWhole
    }

    // MARK: The end of a layer

    /// Moves past what the layer carries, which ends at `end`.
    mutating func pass(to end: Int) {
        offset = max(offset, min(end, layer.end))
    }

    /// Records whatever bytes of the layer are left as one field.
    mutating func finish(as name: LayerFieldName) {
        guard offset < layer.end else { return }
        fields.append(LayerField(name, offset ..< layer.end, value: hidesUnread ? .hidden : .bytes))
        offset = layer.end
    }
}
