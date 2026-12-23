// SPDX-License-Identifier: Apache-2.0

@testable import S3Tally
import SightCapture

/// Packets made up from the published header layouts (RFC 791, 768, 9293 and 8200, and tcpdump.org's page on the tap
/// header), with right lengths and checksums. No byte here was captured.
enum Frames {
    /// Addresses kept for documentation (RFC 5737 and 3849).
    static let here: [UInt8] = [192, 0, 2, 10]
    static let there: [UInt8] = [198, 51, 100, 20]
    static let hereSix: [UInt8] = [0x20, 0x01, 0x0D, 0xB8] + [UInt8](repeating: 0, count: 11) + [0x10]
    static let thereSix: [UInt8] = [0x20, 0x01, 0x0D, 0xB8] + [UInt8](repeating: 0, count: 11) + [0x20]
    static let loopback: [UInt8] = [127, 0, 0, 1]

    /// One end's address and port.
    struct End {
        var address: [UInt8]
        var port: UInt16
    }

    enum Flag {
        static let fin: UInt8 = 0x01
        static let syn: UInt8 = 0x02
        static let psh: UInt8 = 0x08
        static let ack: UInt8 = 0x10
    }

    static func big16(_ value: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    static func big32(_ value: UInt32) -> [UInt8] {
        (0 ..< 4).reversed().map { UInt8(truncatingIfNeeded: value >> UInt32($0 * 8)) }
    }

    static func little(_ value: UInt64, _ width: Int) -> [UInt8] {
        (0 ..< width).map { UInt8(truncatingIfNeeded: value >> UInt64($0 * 8)) }
    }

    /// The Internet checksum (RFC 1071).
    static func checksum(_ bytes: [UInt8]) -> Int {
        var sum = 0
        for index in stride(from: 0, to: bytes.count, by: 2) {
            sum += Int(bytes[index]) << 8 + (index + 1 < bytes.count ? Int(bytes[index + 1]) : 0)
        }
        while sum > 0xFFFF {
            sum = sum & 0xFFFF + sum >> 16
        }
        return ~sum & 0xFFFF
    }

    private static func pseudoHeader(_ source: End, _ destination: End, next: UInt8, length: Int) -> [UInt8] {
        source.address.count == 4
            ? source.address + destination.address + [0, next] + big16(length)
            : source.address + destination.address + big32(UInt32(length)) + [0, 0, 0, next]
    }

    static func ip(_ source: End, _ destination: End, next: UInt8, _ body: [UInt8]) -> [UInt8] {
        guard source.address.count == 4 else {
            return [0x60, 0, 0, 0] + big16(body.count) + [next, 64] + source.address + destination.address + body
        }
        var header: [UInt8] = [0x45, 0] + big16(20 + body.count) + [0, 1, 0x40, 0, 64, next, 0, 0]
            + source.address + destination.address
        header.replaceSubrange(10 ..< 12, with: big16(checksum(header)))
        return header + body
    }

    /// An IP packet with a TCP segment.
    static func tcp(
        _ source: End, _ destination: End, sequence: UInt32, acknowledges: UInt32 = 0, flags: UInt8 = Flag.ack,
        payload: Int = 0
    ) -> [UInt8] {
        var segment = big16(Int(source.port)) + big16(Int(destination.port)) + big32(sequence) + big32(acknowledges)
            + [0x50, flags] + big16(65535) + [0, 0, 0, 0] + [UInt8](repeating: 0x53, count: payload)
        let pseudo = pseudoHeader(source, destination, next: 6, length: segment.count)
        segment.replaceSubrange(16 ..< 18, with: big16(checksum(pseudo + segment)))
        return ip(source, destination, next: 6, segment)
    }

    /// An IP packet with a UDP datagram.
    static func udp(_ source: End, _ destination: End, payload: Int = 0) -> [UInt8] {
        var datagram = big16(Int(source.port)) + big16(Int(destination.port)) + big16(8 + payload) + [0, 0]
            + [UInt8](repeating: 0x53, count: payload)
        let pseudo = pseudoHeader(source, destination, next: 17, length: datagram.count)
        datagram.replaceSubrange(6 ..< 8, with: big16(checksum(pseudo + datagram)))
        return ip(source, destination, next: 17, datagram)
    }

    /// The IP packet in an Ethernet frame between two made-up, locally administered hardware addresses.
    static func ethernet(_ packet: [UInt8]) -> [UInt8] {
        [2, 0, 0, 0, 0, 2, 2, 0, 0, 0, 0, 1] + (packet[0] >> 4 == 6 ? [0x86, 0xDD] : [0x08, 0x00]) + packet
    }

    /// The IP packet as the loopback interface gives it: the address family first, in this machine's byte order.
    static func null(_ packet: [UInt8]) -> [UInt8] {
        [packet[0] >> 4 == 6 ? 30 : 2, 0, 0, 0] + packet
    }

    /// A program as the tap header names it.
    struct Program {
        var process: UInt32
        var name: String
    }

    static func field(_ text: String, _ width: Int) -> [UInt8] {
        let bytes = Array(text.utf8.prefix(width))
        return bytes + [UInt8](repeating: 0, count: width - bytes.count)
    }

    /// The first version of the tap header, all its optional fields included.
    static func tapOne(
        _ frame: [UInt8], link: UInt32, interface: String, sent: Bool, _ program: Program, effective: Program? = nil
    ) -> [UInt8] {
        let family: UInt64 = link == 1 ? (frame[12] == 0x86 ? 30 : 2) : UInt64(frame[0])
        var header = little(156, 4) + little(1, 4) + little(UInt64(link), 4) + field(interface, 24)
        header += little(sent ? 2 : 1, 4) + little(family, 4) + little(link == 1 ? 14 : 4, 4) + little(0, 4)
        header += little(UInt64(program.process), 4) + field(program.name, 20) + little(0, 4)
        header += little(link == 1 ? 6 : 24, 2) + little(0, 2)
        header += little(UInt64(effective?.process ?? 0), 4) + field(effective?.name ?? "", 20)
        // Flow, IP protocol, time and the two UUIDs: none.
        return header + [UInt8](repeating: 0, count: 156 - header.count) + frame
    }

    /// The second version, with its names in the variable part.
    static func tapTwo(
        _ frame: [UInt8], link: UInt32, interface: String, sent: Bool, _ program: Program, effective: Program? = nil
    ) -> [UInt8] {
        let texts: [String?] = [interface, program.name, effective?.name]
        let names: [[UInt8]] = texts.map { text in text.map { Array($0.utf8) + [0] } ?? [] }
        let starts = [40, 40 + names[0].count, 40 + names[0].count + names[1].count]
        let length = starts[2] + names[2].count
        let flags: UInt64 = 0x0008_0000 | (sent ? 2 : 1)
        var header: [UInt8] = [UInt8(length), 0, 0, UInt8(starts[0]), UInt8(starts[1])]
        header += [effective == nil ? 0 : UInt8(starts[2])] + little(UInt64(link), 2)
        header += [UInt8](repeating: 0, count: 20) + little(UInt64(program.process), 4)
        header += little(UInt64(effective?.process ?? 0), 4) + little(flags, 4)
        return header + names.joined() + frame
    }
}

/// Captures made of blocks, through the project's own writer.
enum Capture {
    static func bytes(_ blocks: [PcapngBlock], _ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        try! PcapngWriter.bytes(of: [.section(PcapngSection(byteOrder: order))] + blocks)
    }

    static func interface(_ link: PcapngLinkType, _ name: String? = nil) -> PcapngBlock {
        .interface(PcapngInterface(linkType: link, name: name.map { try! PcapngText(.init($0)) }))
    }

    static func packet(
        _ data: [UInt8], on interface: UInt32 = 0, sent: Bool? = nil, process: UInt32? = nil,
        options: [PcapngOption] = [], time: UInt64 = 1_800_000_000_000_000
    ) -> PcapngBlock {
        .packet(PcapngPacket(
            interfaceID: interface, timestamp: time, originalLength: UInt32(data.count), data: PcapngBytes(data),
            flags: sent.map { PcapngPacketFlags(direction: $0 ? .outbound : .inbound) },
            processes: process.map { [PcapngPacket.ProcessThread(processID: $0, threadID: 0)] } ?? [], others: options
        ))
    }

    /// A block type and two option codes from the ranges the draft leaves for local use, picked for these tests. No
    /// tool is known to write them.
    static let localType: UInt32 = 0x8ABC_DEF0
    static let localOption: UInt16 = 0x8F01
    /// The option that says which of the blocks a packet goes with.
    static let localReference: UInt16 = 0x8F02
    /// Where these tests put a process number in such a block, and how long they make its body. Both are invented.
    static let numberOffset = 21
    static let localBodyBytes = 36

    /// A block for local use whose body is filler but for a process number.
    static func localBlock(
        _ process: UInt32, at offset: Int = numberOffset, bodyBytes: Int = localBodyBytes, bigEndian: Bool = false
    ) -> PcapngBlock {
        var body = [UInt8](repeating: 0xEE, count: bodyBytes)
        let number = Frames.big32(process)
        body.replaceSubrange(offset ..< offset + 4, with: bigEndian ? number : number.reversed())
        return .other(PcapngOtherBlock(blockType: localType, body: PcapngBytes(body)))
    }

    /// A packet's option that refers to a block by a number.
    static func reference(_ value: UInt32, _ order: PcapngByteOrder = .littleEndian) -> PcapngOption {
        own(localReference, value, order)
    }

    /// A number in a section's byte order.
    static func number(_ value: UInt64, _ width: Int, _ order: PcapngByteOrder) -> [UInt8] {
        let bytes = Frames.little(value, width)
        return order == .littleEndian ? bytes : bytes.reversed()
    }

    /// An option of a packet that holds a number of four bytes.
    static func own(_ code: UInt16, _ value: UInt32, _ order: PcapngByteOrder = .littleEndian) -> PcapngOption {
        PcapngOption(code: code, value: PcapngBytes(number(UInt64(value), 4, order)))
    }

    /// Two codes for the options inside a block of a tool's own. Both are invented: sitting 1 did not show them.
    static let nameCode: UInt16 = 0x0F21
    static let extraCode: UInt16 = 0x0F22

    /// One option as the pcapng draft lays it out: code, length, and the value filled up to four bytes.
    static func option(_ code: UInt16, _ value: [UInt8], _ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        number(UInt64(code), 2, order) + number(UInt64(value.count), 2, order) + value
            + [UInt8](repeating: 0, count: (4 - value.count % 4) % 4)
    }

    /// The body of a program's block: the process number at offset 0 and the name at offset 8, as sitting 1 found
    /// them. What stands around the name is a guess that fits the lengths it counted: an option list of the draft's
    /// form, which in the longer block has one more value, of 16 bytes.
    static func ownBody(
        _ process: UInt32, _ name: String, isLong: Bool = false, _ order: PcapngByteOrder = .littleEndian
    ) -> [UInt8] {
        number(UInt64(process), 4, order) + option(nameCode, Array(name.utf8), order)
            + (isLong ? option(extraCode, [UInt8](repeating: 0xA5, count: 16), order) : []) + [0, 0, 0, 0]
    }

    static func ownBlock(
        _ program: Frames.Program, isLong: Bool = false, _ order: PcapngByteOrder = .littleEndian
    ) -> PcapngBlock {
        ownBlock(ownBody(program.process, program.name, isLong: isLong, order))
    }

    /// A block of the type sitting 1 counted, with any body.
    static func ownBlock(_ body: [UInt8]) -> PcapngBlock {
        .other(PcapngOtherBlock(blockType: OwnPrograms.blockType, body: PcapngBytes(body)))
    }
}
