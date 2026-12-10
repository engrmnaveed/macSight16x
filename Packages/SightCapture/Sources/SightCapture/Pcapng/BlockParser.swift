// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Reads the body of a section header, an interface description or an enhanced packet into its value.
///
/// Each takes a cursor over the block after its type and length and before its closing length, whose framing the
/// reader has already checked.
enum BlockParser {
    /// A section header's fields after the versions and section length, which the reader has read.
    static func section(_ cursor: inout BlockCursor) throws(PcapngReadError) -> PcapngSection {
        typealias Code = OptionCode.Section
        var section = PcapngSection(byteOrder: cursor.order)
        var common = CommonOptions()
        try OptionList.read(&cursor, once: Code.once, common: &common) { code, value throws(PcapngReadError) in
            switch code {
            case Code.hardware: section.hardware = OptionList.text(value)
            case Code.operatingSystem: section.operatingSystem = OptionList.text(value)
            case Code.application: section.application = OptionList.text(value)
            default: return false
            }
            return true
        }
        section.comments = common.comments
        section.custom = common.custom
        section.others = common.others
        return section
    }

    /// An interface description: link type, two reserved bytes, snapshot length, options.
    static func interface(_ cursor: inout BlockCursor) throws(PcapngReadError) -> PcapngInterface {
        let linkType = try PcapngLinkType(rawValue: cursor.uint16())
        // Reserved: writers write zero and readers ignore it.
        _ = try cursor.uint16()
        var interface = try PcapngInterface(linkType: linkType, snapLength: cursor.uint32())
        var common = CommonOptions()
        try OptionList.read(&cursor, once: OptionCode.Interface.once, common: &common) { code, value
            throws(PcapngReadError) in
            try interfaceOption(code, &value, into: &interface)
        }
        interface.comments = common.comments
        interface.custom = common.custom
        interface.others = common.others
        return interface
    }

    /// An enhanced packet: interface, timestamp, captured and original lengths, the data padded to four bytes,
    /// options. The interface must be one of the first `interfaceCount` of the section.
    static func packet(_ cursor: inout BlockCursor, interfaceCount: Int) throws(PcapngReadError) -> PcapngPacket {
        let interfaceID = try cursor.uint32()
        let high = try cursor.uint32()
        let low = try cursor.uint32()
        let captured = try Int(cursor.uint32())
        let original = try cursor.uint32()
        // At most 2^32 + 3 in a 64-bit Int, so the sum cannot overflow.
        let padded = (captured + 3) & ~3
        guard padded <= cursor.remaining else { throw .packetPastBlock }
        guard Int(interfaceID) < interfaceCount else { throw .unknownInterface }
        let data = try PcapngBytes(Array(cursor.bytes(captured)))
        try cursor.skip(padded - captured)
        var packet = PcapngPacket(
            interfaceID: interfaceID,
            timestamp: UInt64(high) << 32 | UInt64(low),
            originalLength: original,
            data: data
        )
        var common = CommonOptions()
        try OptionList.read(&cursor, once: OptionCode.Packet.once, common: &common) { code, value
            throws(PcapngReadError) in
            try packetOption(code, &value, into: &packet)
        }
        packet.comments = common.comments
        packet.custom = common.custom
        packet.others = common.others
        return packet
    }

    /// The interface options that are text, by code.
    private static let interfaceText: [UInt16: WritableKeyPath<PcapngInterface, PcapngText?> & Sendable] = [
        OptionCode.Interface.name: \.name,
        OptionCode.Interface.description: \.interfaceDescription,
        OptionCode.Interface.operatingSystem: \.operatingSystem,
        OptionCode.Interface.hardware: \.hardware,
        OptionCode.Interface.timeZoneName: \.timeZoneName,
    ]

    /// The interface options that are speeds of eight bytes, by code.
    private static let interfaceSpeeds: [UInt16: WritableKeyPath<PcapngInterface, UInt64?> & Sendable] = [
        OptionCode.Interface.speed: \.speed,
        OptionCode.Interface.transmitSpeed: \.transmitSpeed,
        OptionCode.Interface.receiveSpeed: \.receiveSpeed,
    ]

    /// The packet options that are counts of eight bytes, by code.
    private static let packetCounts: [UInt16: WritableKeyPath<PcapngPacket, UInt64?> & Sendable] = [
        OptionCode.Packet.dropCount: \.dropCount,
        OptionCode.Packet.packetID: \.packetID,
    ]

    /// Reads one interface option into its field, or returns false for a code without one.
    private static func interfaceOption(
        _ code: UInt16,
        _ value: inout BlockCursor,
        into interface: inout PcapngInterface
    ) throws(PcapngReadError) -> Bool {
        typealias Code = OptionCode.Interface
        if let field = interfaceText[code] {
            interface[keyPath: field] = OptionList.text(value)
            return true
        }
        if let field = interfaceSpeeds[code] {
            interface[keyPath: field] = try OptionList.number(8, &value)
            return true
        }
        switch code {
        case Code.ipv4Address: try interface.ipv4Addresses.append(ipv4Address(value))
        case Code.ipv6Address: try interface.ipv6Addresses.append(ipv6Address(value))
        case Code.macAddress: interface.macAddress = try PcapngBytes(Array(OptionList.exactly(6, value)))
        case Code.euiAddress: interface.euiAddress = try PcapngBytes(Array(OptionList.exactly(8, value)))
        case Code.timestampResolution:
            interface.timestampResolution = try PcapngTimestampResolution(
                rawValue: UInt8(truncatingIfNeeded: OptionList.number(1, &value))
            )
        case Code.frameCheckLength:
            interface.frameCheckLength = try UInt8(truncatingIfNeeded: OptionList.number(1, &value))
        case Code.timestampOffset: interface.timestampOffset = try Int64(bitPattern: OptionList.number(8, &value))
        default: return false
        }
        return true
    }

    /// An `if_IPv4addr`: four bytes of address, then four of mask.
    private static func ipv4Address(_ value: BlockCursor) throws(PcapngReadError) -> PcapngInterface.IPv4Address {
        let bytes = try OptionList.exactly(8, value)
        let start = bytes.startIndex
        return PcapngInterface.IPv4Address(
            address: .ipv4(bytes[start], bytes[start + 1], bytes[start + 2], bytes[start + 3]),
            netmask: .ipv4(bytes[start + 4], bytes[start + 5], bytes[start + 6], bytes[start + 7])
        )
    }

    /// An `if_IPv6addr`: sixteen bytes of address, then the prefix length.
    private static func ipv6Address(_ value: BlockCursor) throws(PcapngReadError) -> PcapngInterface.IPv6Address {
        let bytes = try OptionList.exactly(17, value)
        let start = bytes.startIndex
        // Addresses are bytes in network order, whatever the section's byte order.
        let address = InternetAddress.ipv6(
            high: PcapngByteOrder.bigEndian.load(bytes, at: start, width: 8),
            low: PcapngByteOrder.bigEndian.load(bytes, at: start + 8, width: 8)
        )
        return PcapngInterface.IPv6Address(address: address, prefixLength: bytes[start + 16])
    }

    /// Reads one packet option into its field, or returns false for a code without one.
    private static func packetOption(
        _ code: UInt16,
        _ value: inout BlockCursor,
        into packet: inout PcapngPacket
    ) throws(PcapngReadError) -> Bool {
        typealias Code = OptionCode.Packet
        if let field = packetCounts[code] {
            packet[keyPath: field] = try OptionList.number(8, &value)
            return true
        }
        switch code {
        case Code.flags:
            packet.flags = try PcapngPacketFlags(rawValue: UInt32(truncatingIfNeeded: OptionList.number(4, &value)))
        case Code.queue:
            packet.queue = try UInt32(truncatingIfNeeded: OptionList.number(4, &value))
        case Code.hash:
            let hash = try kindAndBytes(&value, length: PcapngPacket.Hash.length(of:))
            packet.hashes.append(PcapngPacket.Hash(algorithm: hash.kind, value: hash.bytes))
        case Code.verdict:
            let verdict = try kindAndBytes(&value, length: PcapngPacket.Verdict.length(of:))
            packet.verdicts.append(PcapngPacket.Verdict(type: verdict.kind, value: verdict.bytes))
        case Code.processThread:
            guard value.remaining == 8 else { throw .badOptionLength }
            try packet.processes.append(PcapngPacket.ProcessThread(processID: value.uint32(), threadID: value.uint32()))
        default:
            return false
        }
        return true
    }

    /// A value that starts with a byte naming its kind, then bytes of the length the specification gives that
    /// kind, if it gives one: a hash or a verdict.
    private static func kindAndBytes(
        _ value: inout BlockCursor,
        length: (UInt8) -> Int?
    ) throws(PcapngReadError) -> (kind: UInt8, bytes: PcapngBytes) {
        // The value's cursor refuses an empty value as a bad option length.
        let kind = try value.uint8()
        let bytes = Array(value.rest)
        if let expected = length(kind), bytes.count != expected {
            throw .badOptionLength
        }
        return (kind, PcapngBytes(bytes))
    }
}
