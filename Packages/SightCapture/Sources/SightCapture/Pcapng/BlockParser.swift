// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Reads the body of a section header, an interface description or a packet, of any of its three blocks, into its
/// value.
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
        var packet = try packetData(&cursor, interfaceID: interfaceID, interfaceCount: interfaceCount)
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

    /// An obsolete packet (the draft, appendix A): interface and drops in two bytes each, then as an enhanced packet,
    /// but for its options. Of those only the flags and hashes are its own, so an option whose code means something in
    /// an enhanced packet only is kept unread and marked to be left out when the packet is written as one.
    static func obsoletePacket(
        _ cursor: inout BlockCursor,
        interfaceCount: Int
    ) throws(PcapngReadError) -> PcapngPacket {
        let interfaceID = try UInt32(cursor.uint16())
        let drops = try cursor.uint16()
        var packet = try packetData(&cursor, interfaceID: interfaceID, interfaceCount: interfaceCount)
        var common = CommonOptions()
        // One option fewer than the limit, for the drops, which are written back as an option.
        let most = PcapngLimits.optionsPerBlock - 1
        try OptionList.read(&cursor, once: OptionCode.ObsoletePacket.once, most: most, common: &common) { code, value
            throws(PcapngReadError) in
            guard OptionCode.ObsoletePacket.read.contains(code) else { return false }
            return try packetOption(code, &value, into: &packet)
        }
        // All ones says that the number is not known.
        packet.dropCount = drops == .max ? nil : UInt64(drops)
        packet.comments = common.comments
        packet.custom = common.custom
        packet.others = common.others.map { option in
            let isLeftOut = OptionCode.Packet.read.contains(option.code)
            return PcapngOption(code: option.code, value: option.value, isLeftOutOfRewrites: isLeftOut)
        }
        return packet
    }

    /// A simple packet (the draft, section 4.4): the original length, then the data padded to four bytes. It is on the
    /// section's first interface, whose snapshot length says how many bytes were kept, so bytes past those are
    /// refused: a reader that went by the block's length would show them as the packet's.
    static func simplePacket(
        _ cursor: inout BlockCursor,
        firstInterface: PcapngPacketContext?
    ) throws(PcapngReadError) -> PcapngPacket {
        let original = try cursor.uint32()
        guard let firstInterface else { throw .unknownInterface }
        let data = try data(&cursor, count: firstInterface.keptLength(of: original))
        guard cursor.remaining == 0 else { throw .bytesAfterPacket }
        return PcapngPacket(interfaceID: 0, timestamp: nil, originalLength: original, data: data)
    }

    /// A packet's bytes, then their padding to a multiple of four.
    private static func data(_ cursor: inout BlockCursor, count: Int) throws(PcapngReadError) -> PcapngBytes {
        // At most 2^32 + 3 in a 64-bit Int, so the sum cannot overflow.
        let padded = (count + 3) & ~3
        guard padded <= cursor.remaining else { throw .packetPastBlock }
        let data = try PcapngBytes(Array(cursor.bytes(count)))
        try cursor.skip(padded - count)
        return data
    }

    /// What an enhanced and an obsolete packet share after their first four bytes: timestamp, captured and original
    /// lengths, and the data. The interface must be one of the first `interfaceCount` of the section.
    private static func packetData(
        _ cursor: inout BlockCursor,
        interfaceID: UInt32,
        interfaceCount: Int
    ) throws(PcapngReadError) -> PcapngPacket {
        let high = try cursor.uint32()
        let low = try cursor.uint32()
        let captured = try Int(cursor.uint32())
        let original = try cursor.uint32()
        let data = try data(&cursor, count: captured)
        guard Int(interfaceID) < interfaceCount else { throw .unknownInterface }
        return PcapngPacket(
            interfaceID: interfaceID,
            timestamp: UInt64(high) << 32 | UInt64(low),
            originalLength: original,
            data: data
        )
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
