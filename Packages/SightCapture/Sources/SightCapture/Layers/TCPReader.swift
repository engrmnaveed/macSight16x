// SPDX-License-Identifier: Apache-2.0

/// TCP, from RFC 9293 §3.1 and §3.2, with the options for window scale and timestamps from RFC 7323 §2.2 and §3.2 and
/// for selective acknowledgment from RFC 2018 §2 and §3, and the flag RFC 9768 §3.1.1 made of the last reserved bit.
///
/// The fixed fields are read before the header's length is judged. What the segment carries is an HTTP message when its
/// bytes start one, on any port, and is otherwise left as bytes: TLS is later work.
extension LayerDecoder {
    /// The option kinds this reads into fields. Any other is a kind, a length and bytes.
    private enum Option {
        static let end: UInt64 = 0
        static let noOperation: UInt64 = 1
        static let maximumSegmentSize: UInt64 = 2
        static let windowScale: UInt64 = 3
        static let selectivePermitted: UInt64 = 4
        static let selective: UInt64 = 5
        static let timestamps: UInt64 = 8
    }

    /// The flags in the order of their bits, the last nine of the two bytes they share with the header's length.
    private static let flagNames: [LayerFieldName] = [
        .tcp(.accurateCongestion), .tcp(.congestionWindowReduced), .tcp(.congestionEcho), .tcp(.urgent),
        .tcp(.acknowledge), .tcp(.push), .tcp(.reset), .tcp(.synchronize), .tcp(.finish),
    ]

    mutating func readTCP(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        let start = reader.offset
        try reader.number(2, .tcp(.sourcePort))
        try reader.number(2, .tcp(.destinationPort))
        try reader.number(4, .tcp(.sequence))
        try reader.number(4, .tcp(.acknowledgment))
        let word = try reader.word(2)
        let headerLength = reader.size(word, 0 ..< 4, .tcp(.headerLength), unit: 4)
        reader.number(word, 4 ..< 7, .tcp(.reserved))
        reader.flags(word, from: 7, .tcp(.flags), Self.flagNames)
        try reader.number(2, .tcp(.window))
        try reader.number(2, .tcp(.checksum))
        try reader.number(2, .tcp(.urgentPointer))
        // A header of fewer than five words would end inside the fields just read.
        let headerEnd = try reader.headerEnd(headerLength, from: start)
        if headerEnd > reader.offset {
            try reader.group(.tcp(.options)) { reader throws(LayerStop) in
                try readTCPOptions(&reader, until: headerEnd)
            }
        }
        guard HTTPStartLine.isAhead(reader.ahead) else { return .data(reader.rest) }
        // The message may go on in the next segment, wherever this one ends.
        let message = Stretch(start: reader.rest.start, end: reader.rest.end, wireEnd: nil)
        return CarriedBytes(next: .kind(.http), stretch: message)
    }

    /// The options: a kind of one byte, then for all but two of them a length that counts both bytes, then data.
    private mutating func readTCPOptions(_ reader: inout FieldReader, until end: Int) throws(LayerStop) {
        try reader.options(
            until: end,
            .tcp(.option),
            notRead: .tcp(.optionsNotRead),
            budget: &optionsLeft
        ) { reader throws(LayerStop) in
            let kind = try reader.number(1, .tcp(.optionKind))
            if kind == Option.end {
                return false
            }
            if kind == Option.noOperation {
                return true
            }
            let length = try reader.size(1, .tcp(.optionLength))
            try reader.requireOption(length - 2)
            guard Self.isLength(length, rightFor: kind) else { throw .malformed(.optionLength) }
            try Self.readTCPOption(kind, dataLength: length - 2, &reader)
            return true
        }
        try reader.bytes(end - reader.offset, .tcp(.optionPadding))
    }

    /// Whether an option of this kind may have this length.
    private static func isLength(_ length: Int, rightFor kind: UInt64) -> Bool {
        switch kind {
        case Option.maximumSegmentSize: length == 4
        case Option.windowScale: length == 3
        case Option.selectivePermitted: length == 2
        case Option.selective: length >= 10 && (length - 2) % 8 == 0
        case Option.timestamps: length == 10
        default: true
        }
    }

    /// An option's data, whose length has been checked.
    private static func readTCPOption(
        _ kind: UInt64,
        dataLength: Int,
        _ reader: inout FieldReader
    ) throws(LayerStop) {
        switch kind {
        case Option.maximumSegmentSize:
            try reader.number(2, .tcp(.maximumSegmentSize))
        case Option.windowScale:
            try reader.number(1, .tcp(.windowScale))
        case Option.selective:
            for _ in 0 ..< dataLength / 8 {
                try reader.number(4, .tcp(.receivedFrom))
                try reader.number(4, .tcp(.receivedTo))
            }
        case Option.timestamps:
            try reader.number(4, .tcp(.timestamp))
            try reader.number(4, .tcp(.timestampEcho))
        default:
            try reader.bytes(dataLength, .tcp(.optionData))
        }
    }
}
