// SPDX-License-Identifier: Apache-2.0

import S3Shared
@testable import S3Tally
import S3TestSupport
import SightCapture
import Testing

private let here = Frames.End(address: Frames.here, port: 50000)
private let there = Frames.End(address: Frames.there, port: 80)
private let hereSix = Frames.End(address: Frames.hereSix, port: 50001)
private let thereSix = Frames.End(address: Frames.thereSix, port: 53)

/// Reads the headers of a whole packet.
private func headers(_ bytes: [UInt8], _ link: PcapngLinkType) -> PacketHeaders {
    PacketHeaders(ByteWindow(bytes), link: link, wireLength: bytes.count)
}

struct PacketHeadersTests {
    @Test func `a TCP packet gives its ends and its place in the sequence, whatever the link`() throws {
        let packet = Frames.tcp(here, there, sequence: 77, flags: Frames.Flag.ack, payload: 100)
        let links: [(PcapngLinkType, [UInt8])] = [
            (.ethernet, Frames.ethernet(packet)), (.null, Frames.null(packet)), (.loop, [0, 0, 0, 2] + packet),
            (.raw, packet), (.ipv4, packet), (PcapngLinkType(rawValue: 12), packet),
        ]
        for (link, bytes) in links {
            let read = headers(bytes, link)
            #expect(read.shape == .tcp)
            let ends = try #require(read.ends)
            #expect(ends.transport == .tcp && ends.sourcePort == 50000 && ends.destinationPort == 80)
            #expect(ends.source == Address(Frames.here) && ends.destination == Address(Frames.there))
            #expect(ends.sequence == 77 && ends.sequenceLength == 100 && !ends.isOpening)
        }
    }

    @Test func `an IPv6 datagram is read, behind extension headers too`() throws {
        let datagram = Frames.udp(hereSix, thereSix, payload: 9)
        #expect(headers(Frames.null(datagram), .null).ends?.destinationPort == 53)
        let options: [UInt8] = [17, 0, 1, 4, 0, 0, 0, 0]
        let behind = Frames.ip(hereSix, thereSix, next: 60, options + datagram[40...])
        let ends = try #require(headers(behind, .ipv6).ends)
        #expect(ends.transport == .udp && ends.source == Address(Frames.hereSix))
    }

    @Test func `the opening and closing flags take a number each`() {
        let opening = Frames.tcp(here, there, sequence: 1, flags: Frames.Flag.syn)
        let closing = Frames.tcp(here, there, sequence: 1, flags: Frames.Flag.fin | Frames.Flag.ack, payload: 3)
        #expect(headers(opening, .raw).ends?.sequenceLength == 1)
        #expect(headers(opening, .raw).ends?.isOpening == true)
        #expect(headers(closing, .raw).ends?.sequenceLength == 4)
    }

    @Test func `a packet cut after its headers still says how long it was`() {
        let packet = Frames.tcp(here, there, sequence: 1, payload: 1000)
        let cut = PacketHeaders(ByteWindow(Array(packet.prefix(40))), link: .raw, wireLength: packet.count)
        #expect(cut.ends?.sequenceLength == 1000)
        // A packet longer than the length field can say states no length: what the capture says counts.
        var unstated = packet
        unstated.replaceSubrange(2 ..< 4, with: [0, 0])
        #expect(headers(unstated, .raw).ends?.sequenceLength == 1000)
    }

    @Test func `what is not a whole TCP or UDP packet is named and has no ends`() {
        let packet = Frames.tcp(here, there, sequence: 1)
        var fragment = packet
        fragment[7] = 1
        let addresses = [UInt8](repeating: 0, count: 12)
        let raw: [(PacketShape, [UInt8])] = [
            (.icmp, Frames.ip(here, there, next: 1, [8, 0, 0, 0])),
            (.otherTransport, Frames.ip(here, there, next: 50, [0, 0, 0, 0])),
            (.fragment, fragment),
            (.malformed, []),
            // One byte short of the flags, the last field of the transport header that is read.
            (.malformed, Array(packet.prefix(33))),
        ]
        let ethernet: [(PacketShape, [UInt8])] = [
            (.arp, addresses + [0x08, 0x06] + [UInt8](repeating: 0, count: 28)),
            (.notIP, addresses + [0x88, 0x8E, 1, 2]),
            (.malformed, Array(Frames.ethernet(packet).prefix(13))),
            // A VLAN tag with nothing after it.
            (.malformed, addresses + [0x81, 0x00, 0, 1]),
        ]
        for (shape, bytes) in raw {
            #expect(headers(bytes, .raw).shape == shape && headers(bytes, .raw).ends == nil)
        }
        for (shape, bytes) in ethernet {
            #expect(headers(bytes, .ethernet).shape == shape && headers(bytes, .ethernet).ends == nil)
        }
        #expect(headers([0, 0, 0, 1, 0, 0], .null).shape == .notIP)
        #expect(headers(packet, PcapngLinkType(rawValue: 105)).shape == .unknownLink)
    }

    @Test func `a packet behind a VLAN tag is read`() {
        let frame = Frames.ethernet(Frames.tcp(here, there, sequence: 5, payload: 6))
        let tagged = Array(frame[..<12]) + [0x81, 0x00, 0, 7] + frame[12...]
        #expect(headers(tagged, .ethernet).ends?.sequenceLength == 6)
    }

    @Test func `every cut and every changed byte of a packet is read without a trap`() {
        let packets = [
            Frames.ethernet(Frames.tcp(here, there, sequence: 9, payload: 4)), Frames.null(Frames.udp(
                hereSix,
                thereSix
            )),
        ]
        for packet in packets {
            for link in [PcapngLinkType.ethernet, .null, .raw] {
                for length in 0 ... packet.count {
                    _ = headers(Array(packet.prefix(length)), link)
                }
                for index in packet.indices {
                    for value in [UInt8.min, 0x0F, 0x7F, .max] {
                        var changed = packet
                        changed[index] = value
                        _ = headers(changed, link)
                    }
                }
            }
        }
    }
}

struct TapHeaderTests {
    private static let program = Frames.Program(process: 501, name: "s3-lab")
    private static let effective = Frames.Program(process: 502, name: "other")
    private static let frame = Frames.ethernet(Frames.tcp(here, there, sequence: 1))

    @Test func `both published layouts give the same reading`() throws {
        let headers = try [
            #require(TapHeader(ByteWindow(Frames.tapOne(
                Self.frame, link: 1, interface: "en0", sent: true, Self.program, effective: Self.effective
            )))),
            #require(TapHeader(ByteWindow(Frames.tapTwo(
                Self.frame, link: 1, interface: "en0", sent: true, Self.program, effective: Self.effective
            )))),
        ]
        #expect(headers.map(\.version) == [.one, .two])
        for header in headers {
            #expect(header.innerLink == .ethernet && header.interface == .ethernetOrWiFi && header.direction == .sent)
            #expect(header.program == TapHeader.Program(process: 501, isLabName: true))
            #expect(header.effective == TapHeader.Program(process: 502, isLabName: false))
        }
        #expect(headers[0].length == 156)
        #expect(headers[1].length == 40 + 4 + 7 + 6)
    }

    @Test func `a field the second layout leaves out is not known`() throws {
        var bytes = Frames.tapTwo(Self.frame, link: 1, interface: "lo0", sent: false, Self.program)
        bytes[3] = 0
        let header = try #require(TapHeader(ByteWindow(bytes)))
        #expect(header.interface == .notStated && header.direction == .received && header.effective.process == 0)
    }

    @Test func `a header that is cut, or whose length lies, is refused`() {
        let one = Frames.tapOne(Self.frame, link: 1, interface: "en0", sent: true, Self.program)
        for length in 0 ..< 156 {
            #expect(TapHeader(ByteWindow(Array(one.prefix(length)))) == nil)
        }
        for lie in [0, 107, one.count + 1, Int(UInt32.max)] {
            #expect(TapHeader(ByteWindow(Frames.little(UInt64(lie), 4) + one[4...])) == nil)
        }
        // Record type 0: no packet follows.
        #expect(TapHeader(ByteWindow(one[0 ..< 4] + [0] + one[5...])) == nil)
        var two = Frames.tapTwo(Self.frame, link: 1, interface: "en0", sent: true, Self.program)
        two[0] = 39
        #expect(TapHeader(ByteWindow(two)) == nil)
        two[0] = 255
        #expect(TapHeader(ByteWindow(two)) == nil)
    }

    @Test func `a name's place past the header is not followed into the packet`() throws {
        var two = Frames.tapTwo(Self.frame, link: 1, interface: "en0", sent: true, Self.program)
        two[4] = 254
        let header = try #require(TapHeader(ByteWindow(two)))
        #expect(!header.program.isLabName)
    }

    @Test(arguments: [
        ("lo0", InterfaceKind.loopback), ("en0", .ethernetOrWiFi), ("en12", .ethernetOrWiFi), ("utun4", .tunnel),
        ("ipsec0", .tunnel), ("awdl0", .wirelessDirect), ("llw0", .wirelessDirect), ("bridge100", .bridge),
        ("lo", .other), ("english", .other), ("lost0", .other), ("", .notStated),
    ])
    func `an interface's kind comes from its letters`(name: String, kind: InterfaceKind) {
        #expect(InterfaceKind(ByteWindow(Frames.field(name, 24)), at: 0, limit: 24) == kind)
    }

    @Test func `random bytes are read without a trap`() {
        var random = SeededGenerator(seed: 0x5333)
        for _ in 0 ..< 20000 {
            let count = Int.random(in: 0 ... 200, using: &random)
            var bytes = (0 ..< count).map { _ in UInt8.random(in: 0 ... 255, using: &random) }
            if bytes.count > 40, Bool.random(using: &random) {
                // Often enough a header that gets past the first checks.
                let length = UInt64.random(in: 100 ... 200, using: &random)
                bytes.replaceSubrange(0 ..< 8, with: Frames.little(length, 4) + [1, 0, 0, 0])
                bytes.replaceSubrange(8 ..< 12, with: [UInt8.random(in: 0 ... 12, using: &random), 0, 0, 0])
            }
            let window = ByteWindow(bytes)
            if let header = TapHeader(window) {
                #expect(header.length <= bytes.count)
                _ = window.from(header.length).map { PacketHeaders($0, link: header.innerLink, wireLength: 1500) }
            }
            _ = PacketHeaders(window, link: .raw, wireLength: Int.random(in: 0 ... 70000, using: &random))
            _ = PacketHeaders(window, link: .ethernet, wireLength: bytes.count)
        }
    }
}

struct ByteWindowTests {
    @Test func `a read outside the window gives nil`() throws {
        // A slice whose first index is not 0, so that an index taken for an offset would show.
        let window = ByteWindow([9, 9, 1, 2, 3, 4, 9][2 ..< 6])
        #expect(window.big(0, 4) == 0x0102_0304 && window.little(0, 4) == 0x0403_0201)
        #expect(window.big(1, 4) == nil && window.little(-1, 1) == nil && window.byte(4) == nil)
        #expect(window.big(.max, 8) == nil && window.big(0, 0) == nil && window.big(0, 9) == nil)
        #expect(try #require(window.from(4)).byte(0) == nil && window.from(5) == nil)
        #expect(window.from(1, length: 2)?.big(0, 2) == 0x0203)
    }

    @Test func `a field holds a text only whole`() {
        let window = ByteWindow(Array("s3-lab\0s3-labels".utf8))
        #expect(window.holds("s3-lab", at: 0, limit: 20))
        #expect(!window.holds("s3-lab", at: 7, limit: 20))
        #expect(!window.holds("s3-lab", at: 0, limit: 5))
        #expect(!window.holds("s3-lab", at: 99, limit: 20))
    }
}
