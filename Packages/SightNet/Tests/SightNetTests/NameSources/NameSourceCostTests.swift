// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import Testing

/// What one reading costs, for a typical input and for the most expensive inputs the tests can make within the
/// limits. It runs only when `SIGHT_MEASURE` is set, and is meant for a release build:
///
///     SIGHT_MEASURE=1 swift test -c release --package-path Packages/SightNet --filter NameSourceCost
@Suite("Name sources: cost", .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] != nil))
struct NameSourceCostTests {
    /// The mean time of one reading over `rounds`, after one reading to warm up.
    static func mean(_ rounds: Int, _ read: () -> some Equatable) -> Duration {
        let first = read()
        let took = ContinuousClock().measure {
            for _ in 0 ..< rounds {
                guard read() == first else { return }
            }
        }
        return took / rounds
    }

    /// One input to measure: what it is, its bytes, and how many readings to take the mean of.
    struct Case {
        var name: String
        var bytes: [UInt8]
        var rounds: Int
    }

    @Test func `the cost of reading DNS answers`() {
        var lines: [String] = []
        for input in Self.dnsCases() {
            let reading = readDNS(input.bytes)
            let took = Self.mean(input.rounds) { readDNS(input.bytes) }
            let result = Self.dnsOutcome(reading)
            lines.append("DNS \(input.name): \(input.bytes.count) bytes, \(took) a reading; \(result)")
        }
        print(lines.joined(separator: "\n"))
    }

    @Test func `the cost of reading ClientHellos`() {
        var lines: [String] = []
        for input in Self.tlsCases() {
            let reading = readHello(input.bytes)
            let took = Self.mean(input.rounds) { readHello(input.bytes) }
            lines.append("TLS \(input.name): \(input.bytes.count) bytes, \(took) a reading; \(Self.outcome(reading))")
        }
        print(lines.joined(separator: "\n"))
    }

    /// A caller that reads a hello again from the start as its bytes arrive: after every byte, as a review measured,
    /// and waiting each time for the count. Each reading is of a view of the first bytes, with no copy.
    @Test func `the cost of reading a hello again from the start as its bytes arrive`() {
        var lines: [String] = []
        let inputs = [
            TLSClientHelloCountTests.reviewersHello,
            TLSClientHelloCountTests.largest[2],
            HelloInRecords("typical: browser-like, one record", ClientHelloBuilder.browserLike()),
        ]
        for layout in inputs {
            let bytes = layout.bytes
            let everyByte = Self.mean(5) {
                var reading = readHello(bytes, prefix: 0)
                for prefix in 1 ... bytes.count {
                    reading = readHello(bytes, prefix: prefix)
                }
                return reading
            }
            let caller = followCounts(bytes)
            let following = Self.mean(2000) { followCounts(bytes).reading }
            lines.append(
                "TLS read again, \(layout.name): \(bytes.count) bytes; after every byte, \(bytes.count) readings in "
                    + "\(everyByte); waiting for the count, \(caller.readings) readings in \(following); "
                    + Self.outcome(caller.reading)
            )
        }
        print(lines.joined(separator: "\n"))
    }

    static func outcome(_ reading: some Equatable) -> String {
        String("\(reading)".prefix(40))
    }

    /// What a DNS reading came to, so that a measured input is seen to have been read to its end: an input that stops
    /// early would look cheap.
    static func dnsOutcome(_ reading: DNSAnswerReading) -> String {
        guard let answer = reading.answer else { return outcome(reading) }
        return "answer: \(answer.aliasLinks) links, \(answer.addresses.count) addresses, "
            + "\(answer.recordsExamined) records examined, \(answer.recordsSkipped) skipped, "
            + "limits \(answer.limitsReached.map { "\($0)" }.sorted())"
    }

    static func dnsCases() -> [Case] {
        let typical = NameSourceCorpus.dns.first { $0.name == "links" }?.layout.bytes ?? []
        return [
            Case(name: "typical: two links, an A and an AAAA", bytes: typical, rounds: 200_000),
            Case(name: "long names compared in full", bytes: longNamesCompared(), rounds: 2000),
            Case(name: "compressed long names compared in full", bytes: compressedNamesCompared(), rounds: 2000),
            Case(name: "owners through 127 pointers each", bytes: pointerChains(), rounds: 2000),
            Case(name: "last link repeated, names through 127 pointers", bytes: repeatedLink(), rounds: 2000),
        ]
    }

    /// A name of 252 bytes on the wire, 122 labels, that differs from the others only in two letters near its end.
    static func longName(_ last: Int) -> String {
        [String](repeating: "a", count: 120).joined(separator: ".") + "."
            + String(UnicodeScalar(UInt8(ascii: "a") + UInt8(last % 26)))
            + String(UnicodeScalar(UInt8(ascii: "0") + UInt8(last / 26))) + ".example"
    }

    /// The most links the limit allows, of long names, then A records whose owners all point to one more long name
    /// outside the chain: as many records as the limit allows, each owner read in full and compared in full with
    /// every name in the chain.
    static func compressedNamesCompared() -> [UInt8] {
        let links = NameSourceLimits.dnsAliasLinks
        var message = DNSMessageBuilder(
            asking: longName(0),
            (0 ..< links).map { DNSMessageBuilder.Record.alias(longName($0), to: longName($0 + 1)) }
        )
        message.answers.append(DNSMessageBuilder.Record(
            owner: .pointer(12),
            type: 16,
            data: DNSMessageBuilder.labels(longName(99)) + [0]
        ))
        let outside = message.layout().data[links]
        let room = NameSourceLimits.dnsRecordsExamined - links - 1
        message.answers += (0 ..< room).map { _ in .address(.pointer(outside), .ipv4(192, 0, 2, 1)) }
        return message.bytes
    }

    /// The asked name and the most links the limit allows, of long names, and A records whose owners differ from
    /// every name in the chain only in their last byte, so each comparison reads the whole name. As many records as
    /// the limit allows.
    static func longNamesCompared() -> [UInt8] {
        let name = longName
        let links = NameSourceLimits.dnsAliasLinks
        var records = (0 ..< links).map { DNSMessageBuilder.Record.alias(name($0), to: name($0 + 1)) }
        var message = DNSMessageBuilder(asking: name(0), records)
        var index = links + 1
        while message.bytes.count + 270 <= NameSourceLimits.dnsMessageBytes,
              records.count < NameSourceLimits.dnsRecordsExamined
        {
            records.append(.address(name(index % 200 + links + 1), .ipv4(192, 0, 2, UInt8(index % 256))))
            message.answers = records
            index += 1
        }
        return message.bytes
    }

    /// A name of 127 labels of one letter each, 255 bytes on the wire: the longest a name can be. The names differ
    /// only in their last label, so comparing two of them reads both to the end.
    static func deepName(_ index: Int) -> String {
        let last = String(UnicodeScalar(UInt8(ascii: "a") + UInt8(index)))
        return ([String](repeating: "a", count: 126) + [last]).joined(separator: ".")
    }

    /// The worst input a review found: the longest chain the limit allows, of the longest names, then repeats of the
    /// last link up to the limit on records. Each repeat's owner and target are reached through 127 pointers, so
    /// each is read in full, and compared in full with the names of the chain.
    static func repeatedLink() -> [UInt8] {
        let links = NameSourceLimits.dnsAliasLinks
        let repeats = NameSourceLimits.dnsRecordsExamined - links - 2
        let hops = 126
        var message = DNSMessageBuilder(
            asking: deepName(0),
            (0 ..< links).map { DNSMessageBuilder.Record.alias(deepName($0), to: deepName($0 + 1)) }
        )
        // Two records Sight skips, each holding a chain of 126 pointers. Each pointer leads to the one before it, and
        // the first to the name the chain is for, so a name that points to the last takes 127 jumps in all.
        for _ in 0 ..< 2 {
            let blank = [UInt8](repeating: 0, count: 2 * hops)
            message.answers.append(DNSMessageBuilder.Record(owner: .pointer(12), type: 16, data: blank))
        }
        let layout = message.layout()
        var last: [Int] = []
        for (index, end) in [layout.owners[links - 1], layout.data[links - 1]].enumerated() {
            let start = layout.data[links + index]
            var chain = DNSMessageBuilder.pointer(end)
            for hop in 1 ..< hops {
                chain += DNSMessageBuilder.pointer(start + 2 * (hop - 1))
            }
            message.answers[links + index].data = chain
            last.append(start + 2 * (hops - 1))
        }
        for _ in 0 ..< repeats {
            message.answers.append(.alias(.pointer(last[0]), to: .pointer(last[1])))
        }
        return message.bytes
    }

    /// As many records as the limit allows, the A records' owners each reaching a 124-label asked name of 255 bytes
    /// through 126 pointers.
    static func pointerChains() -> [UInt8] {
        let longest = [String](repeating: "a", count: 123).joined(separator: ".") + ".example"
        var message = DNSMessageBuilder(asking: longest, [
            DNSMessageBuilder.Record(owner: .pointer(12), type: 16, data: []),
        ])
        let start = message.layout().data[0]
        var chain = DNSMessageBuilder.pointer(12)
        for index in 1 ..< 126 {
            chain += DNSMessageBuilder.pointer(start + 2 * (index - 1))
        }
        message.answers[0].data = chain
        let last = start + 2 * 125
        message.answers += (0 ..< NameSourceLimits.dnsRecordsExamined - 1).map { _ in
            .address(.pointer(last), .ipv4(192, 0, 2, 1))
        }
        return message.bytes
    }

    static func tlsCases() -> [Case] {
        let typical = ClientHelloBuilder.browserLike().bytes
        var manyExtensions = ClientHelloBuilder()
        let room = (NameSourceLimits.tlsRecordFragmentBytes - manyExtensions.handshake().count) / 4
        manyExtensions.extensions? += (0 ..< room).map { .other(UInt16(0x1000 + $0), []) }
        var manyProtocols = ClientHelloBuilder()
        let names = [[UInt8]](repeating: Array("x".utf8), count: 8000)
        manyProtocols.extensions = [.serverName("www.example.com"), .protocolList(names)]
        var tiny = ClientHelloBuilder.browserLike()
        tiny.extensions = [.serverName("www.example.com"), .other(21, [UInt8](repeating: 0, count: 2400))]
        let size = tiny.handshake().count
        let tinyRecords = tiny.records(fragments: [Int](repeating: 1, count: size)).bytes
        return [
            Case(name: "typical: browser-like, one record", bytes: typical, rounds: 50000),
            Case(name: "typical but its last byte", bytes: Array(typical.dropLast()), rounds: 50000),
            Case(name: "one full record of \(room) empty extensions", bytes: manyExtensions.bytes, rounds: 500),
            Case(name: "8,000 one-byte protocol names", bytes: manyProtocols.bytes, rounds: 500),
            Case(name: "\(size) records of one byte", bytes: tinyRecords, rounds: 500),
        ]
    }
}
