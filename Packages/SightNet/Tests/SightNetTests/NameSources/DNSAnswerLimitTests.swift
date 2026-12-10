// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import Testing

private typealias Message = DNSMessageBuilder
private typealias Record = DNSMessageBuilder.Record

private let first = InternetAddress.ipv4(192, 0, 2, 10)
private let second = InternetAddress.ipv4(198, 51, 100, 20)
private let third = InternetAddress.ipv4(203, 0, 113, 30)
private let sixth = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 0x0000_0000_0000_0006)

/// A plain answer: the asked name has one A record.
private func plain(_ records: [Record] = [.address("api.example.com", first)]) -> Message {
    Message(asking: "api.example.com", records)
}

@Suite("DNS answers: addresses and limits")
struct DNSAnswerLimitTests {
    static func addresses(_ count: Int) -> [DNSMessageBuilder.Record] {
        (0 ..< count).map { .address("api.example.com", .ipv4(198, 51, UInt8($0 / 256), UInt8($0 % 256))) }
    }

    @Test func `sixty-four addresses are kept`() throws {
        let answer = try #require(readDNS(plain(Self.addresses(64)).bytes).answer)

        #expect(answer.addresses.count == 64)
        #expect(answer.limitsReached.isEmpty)
    }

    /// Each address comes from its own record, and 64 records are examined, so the limit of 64 addresses is never
    /// reached: the limit on records is.
    @Test func `with 65 address records, 64 addresses are kept and the records limit is flagged`() throws {
        let answer = try #require(readDNS(plain(Self.addresses(65)).bytes).answer)

        #expect(answer.addressList == Self.addresses(64).map { InternetAddress(octets: $0.data)! })
        #expect(answer.limitsReached == [.records])
    }

    @Test(arguments: [(UInt32(90), UInt32(20)), (20, 90)])
    func `the same address twice is kept once, with the smaller time to live`(early: UInt32, late: UInt32) throws {
        let message = plain([
            .address("api.example.com", first, ttl: early),
            .address("api.example.com", second, ttl: 90),
            .address("API.example.com", first, ttl: late),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addresses == [
            DNSAnswer.Address(address: first, timeToLive: 20),
            DNSAnswer.Address(address: second, timeToLive: 90),
        ])
    }

    @Test func `the first 64 records are examined`() throws {
        let records = Array(repeating: Record.text("api.example.com", [0x61]), count: 63)
            + [.address("api.example.com", first)]
        let answer = try #require(readDNS(plain(records).bytes).answer)

        #expect(answer.recordsExamined == 64)
        #expect(answer.addressList == [first])
        #expect(answer.limitsReached.isEmpty)
    }

    @Test func `the record after the first 64 is not examined, and the limit is flagged`() throws {
        let records = Array(repeating: Record.text("api.example.com", [0x61]), count: 64)
            + [.address("api.example.com", first)]
        let answer = try #require(readDNS(plain(records).bytes).answer)

        #expect(answer.recordsExamined == 64)
        #expect(answer.addresses.isEmpty)
        #expect(answer.limitsReached == [.records])
    }

    @Test(arguments: [
        (UInt32(0), UInt32(0)),
        (1, 1),
        (0x7FFF_FFFF, 0x7FFF_FFFF),
        (0x8000_0000, 0),
        (0xFFFF_FFFF, 0),
    ])
    func `a time to live with its top bit set counts as zero`(stated: UInt32, given: UInt32) throws {
        let answer = try #require(readDNS(plain([.address("api.example.com", first, ttl: stated)]).bytes).answer)

        #expect(answer.addresses.first?.timeToLive == given)
    }

    @Test(arguments: [
        (DNSMessageBuilder.typeA, 3),
        (DNSMessageBuilder.typeA, 5),
        (DNSMessageBuilder.typeA, 16),
        (DNSMessageBuilder.typeAAAA, 4),
        (DNSMessageBuilder.typeAAAA, 15),
        (DNSMessageBuilder.typeA, 0),
    ])
    func `an address of the wrong length is malformed`(type: UInt16, length: Int) {
        let record = Record(owner: .text("api.example.com"), type: type, data: [UInt8](repeating: 7, count: length))
        #expect(readDNS(plain([record]).bytes) == .malformed(.addressLength))
    }

    @Test func `an address of the wrong length in another class is skipped`() throws {
        var record = Record(owner: .text("api.example.com"), type: 1, data: [1, 2, 3])
        record.recordClass = 3
        let answer = try #require(readDNS(plain([record, .address("api.example.com", first)]).bytes).answer)

        #expect(answer.addressList == [first])
    }

    @Test func `a CNAME whose name does not fill its data is malformed`() {
        var short = Record.alias("api.example.com", to: "edge.example.net")
        short.data = []
        short.dataName = .wire(Message.labels("edge.example.net") + [0, 0])
        var long = Record.alias("api.example.com", to: "edge.example.net")
        long.statedLength = Message.labels("edge.example.net").count

        #expect(readDNS(plain([short, .address("edge.example.net", first)]).bytes) == .malformed(.aliasLength))
        #expect(readDNS(plain([long, .address("edge.example.net", first)]).bytes) == .malformed(.aliasLength))
    }
}

@Suite("DNS answers: size, truncation and what follows")
struct DNSAnswerFramingTests {
    @Test func `fewer than twelve bytes is cut short, whatever the flags that arrived say`() {
        var query = plain()
        query.isResponse = false
        query.opcode = 2
        query.responseCode = 3
        for bytes in [plain().bytes, query.bytes] {
            for length in 0 ..< 12 {
                #expect(readDNS(Array(bytes.prefix(length))) == .malformed(.cutShort), "\(length) bytes")
            }
        }
    }

    @Test func `a message of 65,535 bytes is read, and one byte more is refused`() {
        var message = plain()
        message.trailing = [UInt8](repeating: 0xEE, count: NameSourceLimits.dnsMessageBytes - message.bytes.count)
        let largest = message.bytes
        #expect(largest.count == 65535)
        #expect(readDNS(largest).answer?.addressList == [first])
        #expect(readDNS(largest + [0]) == .malformed(.tooLarge))
    }

    @Test func `bytes after the answer section are never read`() {
        var message = plain()
        let expected = readDNS(message.bytes)
        message.trailing = [0xC0, 0xFF, 0x3F, 0x40, 0x00] + [UInt8](repeating: 0xFF, count: 40)

        #expect(readDNS(message.bytes) == expected)
    }

    @Test func `with the truncation bit set, the records that arrived whole are given`() throws {
        var message = plain([.address("api.example.com", first), .address("api.example.com", second)])
        message.isTruncated = true
        let bytes = message.bytes
        let layout = message.layout()

        for cut in layout.owners[1] ..< bytes.count {
            let answer = try #require(readDNS(Array(bytes.prefix(cut))).answer, "cut at \(cut)")
            #expect(answer.addressList == [first], "cut at \(cut)")
            #expect(answer.isTruncated, "cut at \(cut)")
        }
        #expect(readDNS(bytes).answer?.addressList == [first, second])
        #expect(readDNS(bytes).answer?.isTruncated == true)
    }

    @Test func `with the truncation bit set, only a cut is forgiven, and any other error is still an error`() {
        // A whole record that is fine, then one that is whole and breaks the format in the way its error names.
        let wrongLength = Record(owner: .text("api.example.com"), type: 1, data: [1, 2, 3])
        let bad: [(Record, DNSMalformation)] = [
            (wrongLength, .addressLength),
            (.address(.wire([0x40, 0x61, 0]), second), .reservedLabelType),
            (.address(.pointer(4000), second), .pointerNotBackward),
            (.address(.pointer(6), second), .pointerIntoHeader),
            (Self.shortAlias(), .aliasLength),
            (.address(.wire(Self.longName), second), .nameTooLong),
        ]
        for (record, error) in bad {
            for isTruncated in [false, true] {
                var message = plain([.address("api.example.com", first), record])
                message.isTruncated = isTruncated
                #expect(readDNS(message.bytes) == .malformed(error), "\(error), truncated: \(isTruncated)")
            }
        }
    }

    private static func shortAlias() -> Record {
        var alias = Record.alias("api.example.com", to: "edge.example.net")
        alias.data = []
        alias.dataName = .wire(Message.labels("edge.example.net") + [0, 0])
        return alias
    }

    /// A name of 257 bytes on the wire: four labels of 63 bytes, each after its length byte, and the final zero.
    private static let longName: [UInt8] = (0 ..< 4).flatMap { _ in [63] + [UInt8](repeating: 0x61, count: 63) } + [0]

    @Test func `with the truncation bit clear, a cut answer section is malformed`() {
        let message = plain([.address("api.example.com", first), .address("api.example.com", second)])
        let bytes = message.bytes
        for cut in message.layout().owners[0] ..< bytes.count {
            #expect(readDNS(Array(bytes.prefix(cut))) == .malformed(.cutShort), "cut at \(cut)")
        }
    }

    @Test func `even with the truncation bit set, a cut question is malformed`() {
        var message = plain()
        message.isTruncated = true
        let bytes = message.bytes
        for cut in 12 ..< message.layout().owners[0] {
            #expect(readDNS(Array(bytes.prefix(cut))) == .malformed(.cutShort), "cut at \(cut)")
        }
    }

    @Test func `the header's other flags and the id do not matter`() {
        let expected = readDNS(plain().bytes)
        var bytes = plain().bytes
        bytes[0] = 0xFF
        bytes[1] = 0x00
        bytes[2] |= 0x04
        bytes[3] |= 0x70
        bytes[3] &= 0xF0
        #expect(readDNS(bytes) == expected)
    }
}
