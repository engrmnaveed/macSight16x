// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Bytes written in hex, with any spaces and line ends between them.
func hex(_ text: String) -> [UInt8] {
    let digits = text.filter { !$0.isWhitespace }
    precondition(digits.count.isMultiple(of: 2), "an odd number of hex digits")
    var bytes: [UInt8] = []
    var index = digits.startIndex
    while index < digits.endIndex {
        let next = digits.index(index, offsetBy: 2)
        bytes.append(UInt8(digits[index ..< next], radix: 16)!)
        index = next
    }
    return bytes
}

func decode(
    _ bytes: [UInt8],
    _ linkType: PcapngLinkType = .ethernet,
    originalLength: Int? = nil
) -> LayerTree {
    LayerTree(decoding: PcapngBytes(bytes), originalLength: originalLength ?? bytes.count, linkType: linkType)
}

/// A packet and the layers it decodes to, as `LayerTree.summary` writes them. A test prints its name, not its bytes.
struct PacketCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var packet: [UInt8]
    var summary: String

    init(_ name: String, _ packet: [UInt8], _ summary: String) {
        testDescription = name
        self.packet = packet
        self.summary = summary
    }

    /// The same case with the packet in an Ethernet frame of this type.
    func framed(_ type: Int) -> PacketCase {
        PacketCase(testDescription, Packet.ethernet(type, packet), "ethernet, " + summary)
    }
}

/// Builds packets for tests, on documentation addresses only: RFC 5737 and RFC 3849 for IP, RFC 9542 §2.1 for Ethernet.
/// Each length is right unless the test states another.
enum Packet {
    static let here = hex("00005e005301")
    static let there = hex("00005e005302")
    static let source4: [UInt8] = [192, 0, 2, 10]
    static let destination4: [UInt8] = [198, 51, 100, 20]
    static let source6 = hex("20010db8 00000000 00000000 0000000a")
    static let destination6 = hex("20010db8 00000001 00000000 00000014")

    static func u16(_ value: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    static func u32(_ value: Int) -> [UInt8] {
        u16(value >> 16) + u16(value)
    }

    static func ethernet(_ type: Int, _ payload: [UInt8], tags: [[UInt8]] = []) -> [UInt8] {
        there + here + tags.flatMap(\.self) + u16(type) + payload
    }

    static func arp(operation: Int = 1) -> [UInt8] {
        hex("0001 0800 06 04") + u16(operation) + here + source4 + [UInt8](repeating: 0, count: 6) + [192, 0, 2, 1]
    }

    /// An IPv4 packet. `fragment` is the two bytes of flags and offset.
    static func ipv4(
        _ number: UInt8,
        _ payload: [UInt8],
        options: [UInt8] = [],
        fragment: Int = 0,
        headerWords: Int? = nil,
        totalLength: Int? = nil,
        version: Int = 4
    ) -> [UInt8] {
        precondition(options.count.isMultiple(of: 4), "options that do not fill their last word")
        let words = headerWords ?? 5 + options.count / 4
        return [UInt8(version << 4 | words), 0] + u16(totalLength ?? 20 + options.count + payload.count)
            + hex("1234") + u16(fragment) + [64, number] + hex("abcd") + source4 + destination4 + options + payload
    }

    /// An IPv6 packet. `next` is the first next header.
    static func ipv6(_ next: UInt8, _ payload: [UInt8], payloadLength: Int? = nil, version: Int = 6) -> [UInt8] {
        [UInt8(version << 4), 0, 0, 0] + u16(payloadLength ?? payload.count) + [next, 64]
            + source6 + destination6 + payload
    }

    /// An options header, its options padded to a multiple of eight bytes with zeros, which are one-byte padding.
    static func optionsHeader(next: UInt8, _ options: [UInt8] = [], length: UInt8? = nil) -> [UInt8] {
        let padded = options + [UInt8](repeating: 0, count: (14 - options.count % 8) % 8)
        return [next, length ?? UInt8((padded.count + 2) / 8 - 1)] + padded
    }

    /// A Fragment header, its offset in units of eight bytes.
    static func fragmentHeader(next: UInt8, offset: Int, hasMore: Bool) -> [UInt8] {
        [next, 0] + u16(offset << 3 | (hasMore ? 1 : 0)) + hex("01020304")
    }

    /// A jumbo payload option (RFC 2675 §2), which begins at a multiple of four bytes and two.
    static func jumboOption(_ length: Int) -> [UInt8] {
        hex("c204") + u32(length)
    }

    /// A TCP segment. `flags` is the twelve bits after the header's length.
    static func tcp(
        _ payload: [UInt8] = [],
        options: [UInt8] = [],
        flags: Int = 0x18,
        headerWords: Int? = nil
    ) -> [UInt8] {
        precondition(options.count.isMultiple(of: 4), "options that do not fill their last word")
        let words = headerWords ?? 5 + options.count / 4
        return u16(49152) + u16(443) + u32(0x1122_3344) + u32(0x5566_7788) + u16(words << 12 | flags)
            + u16(4096) + hex("beef") + u16(0) + options + payload
    }

    static func udp(_ payload: [UInt8] = [], length: Int? = nil, to port: Int = 53) -> [UInt8] {
        u16(49153) + u16(port) + u16(length ?? 8 + payload.count) + hex("cafe") + payload
    }

    /// An ICMP message for either version: type, code, a checksum, then the rest.
    static func icmp(_ type: UInt8, _ code: UInt8 = 0, _ rest: [UInt8]) -> [UInt8] {
        [type, code] + hex("f00d") + rest
    }
}

extension LayerTree {
    /// The tree as text, one layer or field a line, each part under its whole: the name, where its bytes are, which of
    /// their bits, and the value. A size is given in bytes, with the number written in brackets.
    var outline: String {
        layers.flatMap { Outline.lines(of: $0, depth: 0) }.joined(separator: "\n")
    }

    /// The outline of the first layer of this kind, a quoted one included, or nothing when there is none.
    func outline(_ kind: LayerKind) -> String {
        everyLayer.first { $0.kind == kind }.map { Outline.lines(of: $0, depth: 0).joined(separator: "\n") } ?? ""
    }

    /// Every layer's kind and condition in one line, each before what it carries.
    var summary: String {
        everyLayer.map { layer in
            switch layer.condition {
            case .decoded: layer.kind.rawValue
            case .cutShort: "\(layer.kind.rawValue) (cut short)"
            case let .malformed(reason): "\(layer.kind.rawValue) (malformed \(reason.rawValue))"
            case let .notDecoded(reason): "\(layer.kind.rawValue) (\(reason.rawValue))"
            }
        }.joined(separator: ", ")
    }

    /// Every layer, each before what it carries.
    var everyLayer: [Layer] {
        func all(_ layer: Layer) -> [Layer] {
            [layer] + layer.carried.flatMap(all)
        }
        return layers.flatMap(all)
    }

    /// Every field with no parts, in every layer.
    var everyLeaf: [LayerField] {
        everyLayer.flatMap(\.everyLeaf)
    }
}

extension Layer {
    /// Every field with no parts, of this layer alone.
    var everyLeaf: [LayerField] {
        func leaves(_ field: LayerField) -> [LayerField] {
            field.parts.isEmpty ? [field] : field.parts.flatMap(leaves)
        }
        return fields.flatMap(leaves)
    }

    /// Every field of this name, among the fields and their parts.
    func everyPart(_ name: LayerFieldName) -> [LayerField] {
        func all(_ field: LayerField) -> [LayerField] {
            [field] + field.parts.flatMap(all)
        }
        return fields.flatMap(all).filter { $0.name == name }
    }

    /// The layer's own fields as text, one a line, where each is counted from the layer's first byte, as the RFCs'
    /// figures count: the name, the bytes, which of their bits, and the value.
    var layout: String {
        fields.map { field in
            let place = field.range.lowerBound - range.lowerBound ..< field.range.upperBound - range.lowerBound
            let bits = field.bits.map { " bits \($0)" } ?? ""
            return "\(field.name.parts.name) \(place)\(bits)\(Outline.text(field.value))"
        }.joined(separator: "\n")
    }
}

/// A failed test says what a value is, which the value itself never does.
extension LayerFieldValue: CustomTestStringConvertible {
    public var testDescription: String {
        description + Outline.text(self)
    }
}

private enum Outline {
    static func lines(of layer: Layer, depth: Int) -> [String] {
        var line = "\(layer.kind.rawValue) \(layer.range)"
        if layer.isQuoted {
            line += " quoted"
        }
        switch layer.condition {
        case .decoded: break
        case .cutShort: line += " cut short"
        case let .malformed(reason): line += " malformed: \(reason.rawValue)"
        case let .notDecoded(reason): line += " not decoded: \(reason.rawValue)"
        }
        switch layer.missingBytes {
        case .known(0): break
        case let .known(count): line += ", \(count) missing"
        case .unknown: line += ", may go on"
        }
        return [indent(depth) + line] + layer.fields.flatMap { lines(of: $0, depth: depth + 1) }
            + layer.carried.flatMap { lines(of: $0, depth: depth + 1) }
    }

    static func lines(of field: LayerField, depth: Int) -> [String] {
        let bits = field.bits.map { " bits \($0)" } ?? ""
        let line = "- \(field.name.parts.name) \(field.range)\(bits)\(text(field.value))"
        return [indent(depth) + line] + field.parts.flatMap { lines(of: $0, depth: depth + 1) }
    }

    static func text(_ value: LayerFieldValue) -> String {
        switch value {
        case let .number(number): " = \(number)"
        case let .size(bytes, written): " = \(bytes) bytes (\(written))"
        case let .flag(isSet): isSet ? " = yes" : " = no"
        case let .address(address):
            " = " + AddressPrefix(address: address, length: UInt8(address.octets.count * 8))!.text
        case let .hardwareAddress(address): " = " + address.text
        case let .text(text): " = \"\(text.untrusted)\"" + (text.isTruncated ? " cut" : "")
        case .bytes: " = bytes"
        case .hidden: " = hidden"
        case .group: ""
        }
    }

    static func indent(_ depth: Int) -> String {
        String(repeating: "  ", count: depth)
    }
}

extension LayerFieldName {
    /// The protocol a name belongs to, or `nil` for the two any layer may have, and the name in it.
    var parts: (kind: LayerKind?, name: String) {
        switch self {
        case let .ethernet(name): (.ethernet, name.rawValue)
        case let .arp(name): (.arp, name.rawValue)
        case let .ipv4(name): (.ipv4, name.rawValue)
        case let .ipv6(name): (.ipv6, name.rawValue)
        case let .icmp(name): (.icmp, name.rawValue)
        case let .icmpv6(name): (.icmpv6, name.rawValue)
        case let .tcp(name): (.tcp, name.rawValue)
        case let .udp(name): (.udp, name.rawValue)
        case let .dhcp(name): (.dhcp, name.rawValue)
        case let .http(name): (.http, name.rawValue)
        case .trailer: (nil, "trailer")
        case .undecoded: (nil, "undecoded")
        }
    }
}
