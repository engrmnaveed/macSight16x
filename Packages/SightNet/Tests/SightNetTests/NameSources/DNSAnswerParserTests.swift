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

@Suite("DNS answers: what is used")
struct DNSAnswerUseTests {
    @Test func `an A record for the asked name gives its address and time to live`() throws {
        let answer = try #require(readDNS(plain([.address("api.example.com", first, ttl: 60)]).bytes).answer)

        #expect(answer.askedName.untrusted == "api.example.com")
        #expect(answer.addresses == [DNSAnswer.Address(address: first, timeToLive: 60)])
        #expect(answer.aliasLinks == 0)
        #expect(answer.recordsExamined == 1)
        #expect(answer.recordsSkipped == 0)
        #expect(answer.unusableNames == 0)
        #expect(!answer.isTruncated)
        #expect(answer.limitsReached.isEmpty)
    }

    @Test func `an AAAA record gives an IPv6 address`() throws {
        let answer = try #require(readDNS(plain([.address("api.example.com", sixth)]).bytes).answer)

        #expect(answer.addressList == [sixth])
    }

    @Test func `a response with no answer records gives the name and no addresses`() throws {
        let answer = try #require(readDNS(plain([]).bytes).answer)

        #expect(answer.askedName.untrusted == "api.example.com")
        #expect(answer.addresses.isEmpty)
    }

    @Test func `a query is not used, and the same message as a response is`() {
        var message = plain()
        #expect(readDNS(message.bytes).answer != nil)
        message.isResponse = false
        #expect(readDNS(message.bytes) == .notUsed(.notAResponse))
    }

    @Test(arguments: [1, 2, 4, 8, 5, 15] as [UInt8])
    func `only a standard query's response is used`(opcode: UInt8) {
        var message = plain()
        message.opcode = opcode
        #expect(readDNS(message.bytes) == .notUsed(.notAStandardQuery))
    }

    @Test(arguments: [1, 2, 4, 8, 3, 5, 15] as [UInt8])
    func `a response with an error code is not used`(code: UInt8) {
        var message = plain()
        message.responseCode = code
        #expect(readDNS(message.bytes) == .notUsed(.errorResponse))
    }

    @Test func `exactly one question is used`() {
        var none = plain()
        none.questions = []
        var two = plain()
        two.questions.append(DNSMessageBuilder.Question(name: .text("www.example.com")))
        var stated = plain()
        stated.questionCount = 2

        #expect(readDNS(none.bytes) == .notUsed(.notOneQuestion))
        #expect(readDNS(two.bytes) == .notUsed(.notOneQuestion))
        #expect(readDNS(stated.bytes) == .notUsed(.notOneQuestion))
    }

    @Test(arguments: [3, 4, 254, 255] as [UInt16])
    func `only a question of class IN is used`(questionClass: UInt16) {
        var message = plain()
        message.questions[0].questionClass = questionClass
        #expect(readDNS(message.bytes) == .notUsed(.notClassIN))
    }

    @Test(arguments: [28, 5, 16, 255] as [UInt16])
    func `the question's type does not matter`(type: UInt16) {
        var message = plain()
        message.questions[0].type = type
        #expect(readDNS(message.bytes).answer?.addressList == [first])
    }

    @Test func `the asked name is given in lowercase`() throws {
        let message = Message(asking: "API.Example.COM", [.address("api.EXAMPLE.com", first)])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.askedName.untrusted == "api.example.com")
        #expect(answer.addressList == [first])
    }

    @Test func `underscores and hyphens are part of a usable name`() throws {
        let message = Message(
            asking: "_service._tcp.my-host.example",
            [.address("_service._tcp.my-host.example", first)]
        )
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.askedName.untrusted == "_service._tcp.my-host.example")
    }

    static let unusable: [(String, [UInt8])] = [
        ("a space", Array("api example".utf8)),
        ("a star", Array("*".utf8)),
        ("a dot inside a label", Array("api.example".utf8)),
        ("a byte above ASCII", [0x61, 0xC3, 0xA9]),
        ("a control byte", [0x61, 0x00, 0x62]),
        ("a slash", Array("a/b".utf8)),
    ]

    @Test(arguments: unusable)
    func `an asked name with any other byte is not used`(_ what: String, label: [UInt8]) {
        var message = plain()
        message.questions[0].name = .wire([UInt8(label.count)] + label + Message.labels("example.com") + [0])
        #expect(readDNS(message.bytes) == .notUsed(.askedNameUnusable), "\(what)")
    }

    @Test func `the root as the asked name is not used`() {
        var message = plain()
        message.questions[0].name = .wire([0])
        #expect(readDNS(message.bytes) == .notUsed(.askedNameUnusable))
    }
}

@Suite("DNS answers: aliases")
struct DNSAnswerAliasTests {
    @Test func `addresses are followed through CNAME links from the asked name`() throws {
        let message = Message(asking: "www.example.com", [
            .alias("www.example.com", to: "edge.example.net"),
            .alias("edge.example.net", to: "node.cdn.example"),
            .address("node.cdn.example", first),
            .address("node.cdn.example", second),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.askedName.untrusted == "www.example.com")
        #expect(answer.addressList == [first, second])
        #expect(answer.aliasLinks == 2)
        #expect(answer.recordsSkipped == 0)
    }

    @Test func `the order of the records does not matter`() throws {
        let message = Message(asking: "www.example.com", [
            .address("node.cdn.example", first),
            .alias("edge.example.net", to: "node.cdn.example"),
            .alias("www.example.com", to: "edge.example.net"),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addressList == [first])
        #expect(answer.aliasLinks == 2)
    }

    @Test func `an address whose owner is not reached from the asked name is skipped`() throws {
        let message = Message(asking: "www.example.com", [
            .alias("www.example.com", to: "edge.example.net"),
            .address("edge.example.net", first),
            .address("other.example", second),
            .alias("elsewhere.example", to: "edge.example.net"),
            .address("elsewhere.example", third),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addressList == [first])
        #expect(answer.recordsExamined == 5)
        #expect(answer.recordsSkipped == 3)
    }

    @Test func `a record of another class or type is skipped by its stated length`() throws {
        var chaos = Record.address("api.example.com", second)
        chaos.recordClass = 3
        let message = plain([
            .text("api.example.com", Array("v=example".utf8)),
            chaos,
            Record(owner: .text("api.example.com"), type: 15, data: [0, 10] + Message.labels("mail.example") + [0]),
            Record(owner: .text("api.example.com"), type: 99, data: [0xC0, 0x00, 0xFF]),
            .address("api.example.com", first),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addressList == [first])
        #expect(answer.recordsSkipped == 4)
    }

    @Test func `a CNAME of another class is not followed, and is skipped by its stated length`() throws {
        var other = Record.alias("www.example.com", to: "edge.example.net")
        other.recordClass = 3
        let message = Message(asking: "www.example.com", [
            other,
            .address("edge.example.net", first),
            .address("www.example.com", second),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addressList == [second])
        #expect(answer.aliasLinks == 0)
        #expect(answer.recordsSkipped == 2)
        #expect(answer.unusableNames == 0)

        // Its data is not read at all, so data that is no name is not an error.
        var noName = Record(owner: .text("www.example.com"), type: Message.typeCNAME, data: [0xFF, 0xFF, 0xFF])
        noName.recordClass = 255
        let skipped = Message(asking: "www.example.com", [noName, .address("www.example.com", second)])
        #expect(readDNS(skipped.bytes).answer?.addressList == [second])
    }

    @Test func `the time to live through links is the smallest on the way`() throws {
        let message = Message(asking: "www.example.com", [
            .alias("www.example.com", to: "edge.example.net", ttl: 30),
            .alias("edge.example.net", to: "node.cdn.example", ttl: 3600),
            .address("edge.example.net", second, ttl: 600),
            .address("node.cdn.example", first, ttl: 900),
            .address("node.cdn.example", third, ttl: 5),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addresses == [
            DNSAnswer.Address(address: second, timeToLive: 30),
            DNSAnswer.Address(address: first, timeToLive: 30),
            DNSAnswer.Address(address: third, timeToLive: 5),
        ])
    }

    @Test func `two CNAME records with different targets for one name are malformed`() {
        let message = Message(asking: "www.example.com", [
            .alias("www.example.com", to: "one.example.net"),
            .alias("www.example.com", to: "two.example.net"),
            .address("one.example.net", first),
        ])
        #expect(readDNS(message.bytes) == .malformed(.conflictingAliases))
    }

    @Test(arguments: [(UInt32(50), UInt32(40)), (40, 50)])
    func `the same CNAME record twice is one link, with the smaller time to live`(early: UInt32, late: UInt32) throws {
        let message = Message(asking: "www.example.com", [
            .alias("www.example.com", to: "one.example.net", ttl: early),
            .alias("WWW.example.com", to: "ONE.example.net", ttl: late),
            .address("one.example.net", first),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.aliasLinks == 1)
        #expect(answer.addresses == [DNSAnswer.Address(address: first, timeToLive: 40)])
    }

    @Test func `a CNAME chain that comes back to itself is malformed`() {
        let loop = Message(asking: "www.example.com", [
            .alias("www.example.com", to: "edge.example.net"),
            .alias("edge.example.net", to: "www.example.com"),
        ])
        let selfLink = Message(asking: "www.example.com", [.alias("www.example.com", to: "www.example.com")])

        #expect(readDNS(loop.bytes) == .malformed(.aliasLoop))
        #expect(readDNS(selfLink.bytes) == .malformed(.aliasLoop))
    }

    @Test func `a CNAME target that breaks the name rule ends the chain and is counted`() throws {
        let message = Message(asking: "www.example.com", [
            .alias(.text("www.example.com"), to: .wire([5] + Array("ed ge".utf8) + Message.labels("example") + [0])),
            .address(.wire([5] + Array("ed ge".utf8) + Message.labels("example") + [0]), first),
            .address("www.example.com", second),
        ])
        let answer = try #require(readDNS(message.bytes).answer)

        #expect(answer.addressList == [second])
        #expect(answer.aliasLinks == 0)
        #expect(answer.unusableNames == 2)
    }

    static func chain(links: Int) -> DNSMessageBuilder {
        let names = (0 ... links).map { "n\($0).example" }
        var records = zip(names, names.dropFirst()).map { Record.alias($0, to: $1) }
        records += names.map { Record.address($0, .ipv4(192, 0, 2, UInt8($0.dropFirst().prefix { $0 != "." })!)) }
        return Message(asking: names[0], records)
    }

    @Test func `eight links are followed`() throws {
        let answer = try #require(readDNS(Self.chain(links: 8).bytes).answer)

        #expect(answer.aliasLinks == 8)
        #expect(answer.addresses.count == 9)
        #expect(answer.limitsReached.isEmpty)
    }

    @Test func `the ninth link is not followed, and the limit is flagged`() throws {
        let answer = try #require(readDNS(Self.chain(links: 9).bytes).answer)

        #expect(answer.aliasLinks == 8)
        #expect(answer.addresses.count == 9)
        #expect(!answer.addressList.contains(.ipv4(192, 0, 2, 9)))
        #expect(answer.limitsReached == [.aliasLinks])
    }
}
