// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

private typealias Message = DNSMessageBuilder
private typealias Record = DNSMessageBuilder.Record

private let first = InternetAddress.ipv4(192, 0, 2, 10)
/// Where the question's name starts: right after the twelve-byte header.
private let questionName = 12

@Suite("DNS names: compression")
struct DNSCompressionTests {
    @Test func `an owner that points back to the question's name is that name`() {
        let message = Message(asking: "api.example.com", [.address(.pointer(questionName), first)])
        #expect(readDNS(message.bytes).answer?.addressList == [first])
    }

    @Test func `labels that end in a pointer join the name pointed to`() throws {
        // "edge" then a pointer to "example.com" inside the question's name.
        let message = Message(asking: "api.example.com", [
            .alias(.pointer(questionName), to: .text("edge", then: questionName + 4)),
            .address(.text("edge.example.com"), first),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addressList == [first])
        #expect(answer.aliasLinks == 1)
    }

    @Test func `a pointer may point to a name that itself ends in a pointer`() {
        var message = Message(asking: "api.example.com", [
            .alias(.pointer(questionName), to: .text("edge", then: questionName + 4)),
        ])
        let target = message.layout().data[0]
        message.answers.append(.address(.pointer(target), first))
        #expect(readDNS(message.bytes).answer?.addressList == [first])
    }

    @Test func `a pointer forward is malformed`() {
        var message = Message(asking: "api.example.com", [.address(.pointer(questionName), first)])
        let owner = message.layout().owners[0]
        message.answers[0].owner = .pointer(owner + 2)
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test func `a pointer to itself is malformed`() {
        var message = Message(asking: "api.example.com", [.address(.pointer(questionName), first)])
        let owner = message.layout().owners[0]
        message.answers[0].owner = .pointer(owner)
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test func `a pointer back to the labels it ends is malformed, so a loop through a label cannot form`() {
        var message = Message(asking: "api.example.com", [.address(.pointer(questionName), first)])
        let owner = message.layout().owners[0]
        message.answers[0].owner = .text("loop", then: owner)
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test func `two pointers that point at each other are malformed`() {
        // A record's data holds a pointer to the owner, and the owner points to the data.
        var message = Message(asking: "api.example.com", [
            Record(owner: .pointer(questionName), type: 16, data: [0, 0]),
            .address(.pointer(questionName), first),
        ])
        let layout = message.layout()
        message.answers[0].data = Message.pointer(layout.owners[1])
        message.answers[1].owner = .pointer(layout.data[0])
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test func `a pointer back to the labels it ends, after a first jump, is malformed`() {
        // The owner points into a skipped record whose data is "a" and then a pointer back to that "a".
        var message = Message(asking: "api.example.com", [
            Record(owner: .pointer(questionName), type: 16, data: [0, 0, 0, 0]),
            .address(.pointer(questionName), first),
        ])
        let start = message.layout().data[0]
        message.answers[0].data = [1, UInt8(ascii: "a")] + Message.pointer(start)
        message.answers[1].owner = .pointer(start)
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test func `a pointer to labels that run into the name that points to them is malformed`() {
        // A skipped record's data ends in a length byte whose label would take in the next record's owner.
        var message = Message(asking: "api.example.com", [
            Record(owner: .pointer(questionName), type: 16, data: [5]),
            .address(.pointer(questionName), first),
        ])
        message.answers[1].owner = .pointer(message.layout().data[0])
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test func `labels a pointer leads to may not run into the labels that point to them, even to a zero byte there`() {
        // A skipped record's data is the length byte 2. The next record's owner follows at once: a label of three
        // bytes, whose second byte is zero, and then a pointer back to that length byte. From there the label of two
        // bytes would be the owner's first two bytes, and the zero byte after them would end the name inside the
        // owner that points to it.
        var message = Message(asking: "api.example.com", [
            Record(owner: .pointer(questionName), type: 16, data: [2]),
            .address(.pointer(questionName), first),
        ])
        let target = message.layout().data[0]
        message.answers[1].owner = .wire([3, UInt8(ascii: "a"), 0, UInt8(ascii: "b")] + Message.pointer(target))
        #expect(readDNS(message.bytes) == .malformed(.pointerNotBackward))
    }

    @Test(arguments: [0, 1, 6, 11])
    func `a pointer into the header is malformed`(offset: Int) {
        let message = Message(asking: "api.example.com", [.address(.pointer(offset), first)])
        #expect(readDNS(message.bytes) == .malformed(.pointerIntoHeader))
    }

    @Test func `a pointer in the question can only point into the header`() {
        var message = Message(asking: "api.example.com", [])
        message.questions[0].name = .text("api", then: 4)
        #expect(readDNS(message.bytes) == .malformed(.pointerIntoHeader))
    }

    /// A message whose A record's owner reaches the question's name through `jumps` pointers: a chain of
    /// pointers, each to the one before, sits inside a record Sight skips.
    static func pointerChain(jumps: Int) -> [UInt8] {
        var message = Message(asking: "api.example.com", [
            Record(owner: .pointer(questionName), type: 16, data: []),
            .address(.pointer(questionName), first),
        ])
        let start = message.layout().data[0]
        let links = jumps - 1
        var chain = Message.pointer(questionName)
        for index in 1 ..< max(1, links) {
            chain += Message.pointer(start + 2 * (index - 1))
        }
        message.answers[0].data = chain
        message.answers[1].owner = .pointer(start + 2 * (max(1, links) - 1))
        return message.bytes
    }

    @Test func `a name may follow 127 pointers, and not 128`() {
        #expect(readDNS(Self.pointerChain(jumps: 2)).answer?.addressList == [first])
        #expect(readDNS(Self.pointerChain(jumps: 127)).answer?.addressList == [first])
        #expect(readDNS(Self.pointerChain(jumps: 128)) == .malformed(.tooManyPointerJumps))
    }

    @Test(arguments: [0x40, 0x41, 0x7F, 0x80, 0xBF] as [UInt8])
    func `the two reserved label types are malformed`(lengthByte: UInt8) {
        let message = Message(asking: "api.example.com", [.address(.wire([lengthByte, 0x61, 0x62, 0]), first)])
        #expect(readDNS(message.bytes) == .malformed(.reservedLabelType))
    }
}

@Suite("DNS names: length")
struct DNSNameLengthTests {
    /// A name of `wireBytes` bytes on the wire: labels of up to 63 letters, then "example" and the final zero.
    static func name(wireBytes: Int) -> String {
        // "example" and its length byte take 8 bytes, and the final zero byte 1.
        var labels = ["example"]
        var left = wireBytes - 1 - 8
        while left > 0 {
            let size = min(63, left - 1)
            labels.insert(String(repeating: "a", count: size), at: 0)
            left -= size + 1
        }
        return labels.joined(separator: ".")
    }

    @Test func `a name of 255 bytes on the wire is read, and one of 256 is malformed`() throws {
        let longest = Self.name(wireBytes: 255)
        #expect(longest.utf8.count == NameSourceLimits.nameTextBytes)
        let answer = try #require(readDNS(Message(asking: longest, [.address(longest, first)]).bytes).answer)
        #expect(answer.askedName.untrusted == longest)

        let tooLong = Self.name(wireBytes: 256)
        #expect(readDNS(Message(asking: tooLong, []).bytes) == .malformed(.nameTooLong))
    }

    @Test func `a name made too long through a pointer is malformed`() {
        let longest = Self.name(wireBytes: 255)
        let message = Message(asking: longest, [.address(.text("a", then: questionName), first)])
        #expect(readDNS(message.bytes) == .malformed(.nameTooLong))
    }

    @Test func `a label of 63 bytes is read`() throws {
        let name = String(repeating: "b", count: 63) + ".example"
        let answer = try #require(readDNS(Message(asking: name, [.address(name, first)]).bytes).answer)
        #expect(answer.addressList == [first])
    }
}
