// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Builds DNS messages from their parts (RFC 1035 §4.1), so that each test changes one thing in a valid message.
/// Names and addresses are the ones reserved for documentation and examples.
struct DNSMessageBuilder {
    /// A name as it is written on the wire.
    enum Name: Sendable {
        /// Dotted text, written as labels and a final zero byte, uncompressed.
        case text(String)
        /// Exactly these bytes: labels, pointers, or anything else.
        case wire([UInt8])

        /// Labels for `text`, then a compression pointer to `offset` in place of the final zero byte.
        static func text(_ text: String, then offset: Int) -> Name {
            .wire(DNSMessageBuilder.labels(text) + DNSMessageBuilder.pointer(offset))
        }

        /// A name that is only a compression pointer to `offset`.
        static func pointer(_ offset: Int) -> Name {
            .wire(DNSMessageBuilder.pointer(offset))
        }

        var bytes: [UInt8] {
            switch self {
            case let .text(text): DNSMessageBuilder.labels(text) + [0]
            case let .wire(bytes): bytes
            }
        }
    }

    /// One resource record (RFC 1035 §4.1.3).
    struct Record: Sendable {
        var owner: Name
        var type: UInt16
        var recordClass: UInt16 = DNSMessageBuilder.classIN
        var timeToLive: UInt32 = 300
        /// The record's data, or a name written as its data.
        var data: [UInt8] = []
        var dataName: Name?
        /// A length to write in place of the data's real length.
        var statedLength: Int?

        static func address(_ owner: Name, _ address: InternetAddress, ttl: UInt32 = 300) -> Record {
            Record(
                owner: owner,
                type: address.family == .ipv4 ? DNSMessageBuilder.typeA : DNSMessageBuilder.typeAAAA,
                timeToLive: ttl,
                data: address.octets
            )
        }

        static func address(_ owner: String, _ address: InternetAddress, ttl: UInt32 = 300) -> Record {
            .address(.text(owner), address, ttl: ttl)
        }

        static func alias(_ owner: Name, to target: Name, ttl: UInt32 = 300) -> Record {
            Record(owner: owner, type: DNSMessageBuilder.typeCNAME, timeToLive: ttl, dataName: target)
        }

        static func alias(_ owner: String, to target: String, ttl: UInt32 = 300) -> Record {
            .alias(.text(owner), to: .text(target), ttl: ttl)
        }

        static func text(_ owner: String, _ data: [UInt8]) -> Record {
            Record(owner: .text(owner), type: 16, data: [UInt8(data.count)] + data)
        }
    }

    /// One question (RFC 1035 §4.1.2).
    struct Question: Sendable {
        var name: Name
        var type: UInt16 = DNSMessageBuilder.typeA
        var questionClass: UInt16 = DNSMessageBuilder.classIN
    }

    static let typeA: UInt16 = 1
    static let typeCNAME: UInt16 = 5
    static let typeAAAA: UInt16 = 28
    static let classIN: UInt16 = 1
    static let headerBytes = 12

    var id: UInt16 = 0x2B67
    var isResponse = true
    var opcode: UInt8 = 0
    var isTruncated = false
    var responseCode: UInt8 = 0
    /// Counts to write in place of the real ones.
    var questionCount: Int?
    var answerCount: Int?
    var questions: [Question]
    var answers: [Record] = []
    /// Bytes after the answer section, which the parser never reads: authority and additional records.
    var trailing: [UInt8] = []

    init(asking name: String = "api.example.com", _ answers: [Record] = []) {
        questions = [Question(name: .text(name))]
        self.answers = answers
    }

    static func pointer(_ offset: Int) -> [UInt8] {
        [0xC0 | UInt8(offset >> 8), UInt8(offset & 0xFF)]
    }

    static func labels(_ text: String) -> [UInt8] {
        guard !text.isEmpty else { return [] }
        return text.split(separator: ".", omittingEmptySubsequences: false).flatMap { label in
            [UInt8(label.utf8.count)] + Array(label.utf8)
        }
    }

    /// Where things are in the built message, for tests that point at them.
    struct Layout {
        var writer: ByteWriter
        /// Where each answer record's owner name starts.
        var owners: [Int] = []
        /// Where each answer record's data starts.
        var data: [Int] = []

        var bytes: [UInt8] {
            writer.bytes
        }
    }

    func layout() -> Layout {
        var writer = ByteWriter()
        writer.uint16(id)
        var flags: UInt16 = isResponse ? 0x8000 : 0
        flags |= UInt16(opcode & 0x0F) << 11
        flags |= isTruncated ? 0x0200 : 0
        flags |= 0x0100 | 0x0080
        flags |= UInt16(responseCode & 0x0F)
        writer.uint16(flags)
        writer.length("question count", width: 2, value: questionCount ?? questions.count)
        writer.length("answer count", width: 2, value: answerCount ?? answers.count)
        writer.length("authority count", width: 2, value: 0)
        writer.length("additional count", width: 2, value: 0)
        for question in questions {
            write(question.name, into: &writer)
            writer.uint16(question.type)
            writer.uint16(question.questionClass)
        }
        var layout = Layout(writer: writer)
        for record in answers {
            layout.owners.append(layout.writer.count)
            write(record.owner, into: &layout.writer)
            layout.writer.uint16(record.type)
            layout.writer.uint16(record.recordClass)
            layout.writer.uint32(record.timeToLive)
            let data = record.dataName?.bytes ?? record.data
            layout.writer.length("data length", width: 2, value: record.statedLength ?? data.count)
            layout.data.append(layout.writer.count)
            if let name = record.dataName {
                write(name, into: &layout.writer)
            } else {
                layout.writer.append(record.data)
            }
        }
        layout.writer.append(trailing)
        return layout
    }

    /// Writes a name, remembering each label's length byte when the name is plain text.
    private func write(_ name: Name, into writer: inout ByteWriter) {
        guard case let .text(text) = name, !text.isEmpty else {
            writer.append(name.bytes)
            return
        }
        for label in text.split(separator: ".", omittingEmptySubsequences: false) {
            writer.length("label length", width: 1, value: label.utf8.count)
            writer.append(Array(label.utf8))
        }
        writer.byte(0)
    }

    var bytes: [UInt8] {
        layout().bytes
    }
}

/// Reads bytes with the parser under test.
func readDNS(_ bytes: [UInt8]) -> DNSAnswerReading {
    DNSAnswerParser.parse(bytes.span)
}

extension DNSAnswerReading {
    /// The answer, if the reading is one.
    var answer: DNSAnswer? {
        if case let .answer(answer) = self {
            return answer
        }
        return nil
    }
}

extension DNSAnswer {
    /// The addresses alone, in order.
    var addressList: [InternetAddress] {
        addresses.map(\.address)
    }
}
