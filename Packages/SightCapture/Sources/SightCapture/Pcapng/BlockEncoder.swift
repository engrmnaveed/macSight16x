// SPDX-License-Identifier: Apache-2.0

/// Appends one block's bytes, after checking that a reader would read it back as it is.
enum BlockEncoder {
    /// A section header: version 1.0, its section length not stated, then its options.
    static func section(_ section: PcapngSection, into output: inout [UInt8]) throws(PcapngWriteError) {
        typealias Code = OptionCode.Section
        let order = section.byteOrder
        try block(BlockType.sectionHeader, order: order, into: &output) { out throws(PcapngWriteError) in
            order.append(UInt64(PcapngByteOrder.magic), width: 4, to: &out)
            order.append(1, width: 2, to: &out)
            order.append(0, width: 2, to: &out)
            // All ones is -1: the writer streams, so it cannot know the section's length.
            order.append(UInt64.max, width: 8, to: &out)
            var options = OptionWriter(order: order)
            try options.text(Code.hardware, section.hardware, into: &out)
            try options.text(Code.operatingSystem, section.operatingSystem, into: &out)
            try options.text(Code.application, section.application, into: &out)
            try options.common(
                CommonOptions(comments: section.comments, custom: section.custom, others: section.others),
                fields: Code.read,
                once: Code.once,
                into: &out
            )
            options.finish(into: &out)
        }
    }

    /// An interface description: link type, zero, snapshot length, then its options.
    static func interface(
        _ interface: PcapngInterface,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        try check(interface)
        try block(BlockType.interfaceDescription, order: order, into: &output) { out throws(PcapngWriteError) in
            order.append(UInt64(interface.linkType.rawValue), width: 2, to: &out)
            order.append(0, width: 2, to: &out)
            order.append(UInt64(interface.snapLength), width: 4, to: &out)
            var options = OptionWriter(order: order)
            try interfaceOptions(interface, &options, into: &out)
            options.finish(into: &out)
        }
    }

    /// An enhanced packet: interface, timestamp, lengths, the data padded to four bytes, then its options.
    static func packet(
        _ packet: PcapngPacket,
        context: PcapngPacketContext,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        let captured = packet.data.count
        guard captured <= PcapngLimits.blockBytes - BlockType.packetMinimumBytes else { throw .blockTooLarge }
        guard Int(packet.originalLength) >= captured else { throw .originalShorterThanCaptured }
        guard context.snapLength == 0 || captured <= Int(context.snapLength) else { throw .longerThanSnapLength }
        try check(packet)
        try block(BlockType.enhancedPacket, order: order, into: &output) { out throws(PcapngWriteError) in
            order.append(UInt64(packet.interfaceID), width: 4, to: &out)
            order.append(packet.timestamp >> 32, width: 4, to: &out)
            order.append(packet.timestamp & 0xFFFF_FFFF, width: 4, to: &out)
            order.append(UInt64(captured), width: 4, to: &out)
            order.append(UInt64(packet.originalLength), width: 4, to: &out)
            out.append(contentsOf: packet.data)
            OptionWriter.pad(captured, into: &out)
            var options = OptionWriter(order: order)
            try packetOptions(packet, &options, into: &out)
            options.finish(into: &out)
        }
    }

    /// Another block, written as it was kept.
    static func other(
        _ other: PcapngOtherBlock,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        guard !BlockType.isReservedForWriting(other.blockType) else { throw .reservedBlockType }
        guard case let .kept(body) = other.content else { throw .otherBlockWithoutBody }
        guard body.count % 4 == 0 else { throw .bodyNotAligned }
        guard body.count <= PcapngLimits.blockBytes - BlockType.minimumBytes else { throw .blockTooLarge }
        try block(other.blockType, order: order, into: &output) { out throws(PcapngWriteError) in
            out.append(contentsOf: body)
        }
    }

    /// Appends a block's type, its length, what `body` appends, and its length again.
    private static func block(
        _ type: UInt32,
        order: PcapngByteOrder,
        into output: inout [UInt8],
        body: (inout [UInt8]) throws(PcapngWriteError) -> Void
    ) throws(PcapngWriteError) {
        let start = output.count
        order.append(UInt64(type), width: 4, to: &output)
        // The length, written once the body is.
        order.append(0, width: 4, to: &output)
        try body(&output)
        let length = output.count - start + BlockType.trailerBytes
        guard length <= PcapngLimits.blockBytes else { throw .blockTooLarge }
        order.replace(UInt32(length), at: start + 4, in: &output)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// Refuses interface options the specification does not allow.
    private static func check(_ interface: PcapngInterface) throws(PcapngWriteError) {
        for entry in interface.ipv4Addresses {
            guard entry.address.family == .ipv4, entry.netmask.family == .ipv4 else { throw .badOptionValue }
        }
        for entry in interface.ipv6Addresses {
            guard entry.address.family == .ipv6, entry.prefixLength <= 128 else { throw .badOptionValue }
        }
        guard interface.macAddress.map({ $0.count == 6 }) ?? true,
              interface.euiAddress.map({ $0.count == 8 }) ?? true
        else { throw .badOptionValue }
        // The specification gives one speed when both directions share it, and then no separate ones.
        guard interface.speed == nil || (interface.transmitSpeed == nil && interface.receiveSpeed == nil) else {
            throw .badOptionValue
        }
    }

    /// Refuses packet options the specification does not allow.
    private static func check(_ packet: PcapngPacket) throws(PcapngWriteError) {
        guard !(packet.flags?.hasReservedBits ?? false) else { throw .badOptionValue }
        for hash in packet.hashes {
            guard PcapngPacket.Hash.length(of: hash.algorithm).map({ $0 == hash.value.count }) ?? true else {
                throw .badOptionValue
            }
        }
        for verdict in packet.verdicts {
            guard PcapngPacket.Verdict.length(of: verdict.type).map({ $0 == verdict.value.count }) ?? true else {
                throw .badOptionValue
            }
        }
    }

    private static func interfaceOptions(
        _ interface: PcapngInterface,
        _ options: inout OptionWriter,
        into out: inout [UInt8]
    ) throws(PcapngWriteError) {
        typealias Code = OptionCode.Interface
        try options.text(Code.name, interface.name, into: &out)
        try options.text(Code.description, interface.interfaceDescription, into: &out)
        for entry in interface.ipv4Addresses {
            try options.add(Code.ipv4Address, entry.address.octets + entry.netmask.octets, into: &out)
        }
        for entry in interface.ipv6Addresses {
            try options.add(Code.ipv6Address, entry.address.octets + [entry.prefixLength], into: &out)
        }
        if let mac = interface.macAddress {
            try options.add(Code.macAddress, mac, into: &out)
        }
        if let eui = interface.euiAddress {
            try options.add(Code.euiAddress, eui, into: &out)
        }
        try options.number(Code.speed, interface.speed, width: 8, into: &out)
        try options.number(
            Code.timestampResolution,
            interface.timestampResolution.map { UInt64($0.rawValue) },
            width: 1,
            into: &out
        )
        try options.text(Code.operatingSystem, interface.operatingSystem, into: &out)
        try options.number(Code.frameCheckLength, interface.frameCheckLength.map(UInt64.init), width: 1, into: &out)
        try options.number(
            Code.timestampOffset,
            interface.timestampOffset.map { UInt64(bitPattern: $0) },
            width: 8,
            into: &out
        )
        try options.text(Code.hardware, interface.hardware, into: &out)
        try options.number(Code.transmitSpeed, interface.transmitSpeed, width: 8, into: &out)
        try options.number(Code.receiveSpeed, interface.receiveSpeed, width: 8, into: &out)
        try options.text(Code.timeZoneName, interface.timeZoneName, into: &out)
        try options.common(
            CommonOptions(comments: interface.comments, custom: interface.custom, others: interface.others),
            fields: Code.read,
            once: Code.once,
            into: &out
        )
    }

    private static func packetOptions(
        _ packet: PcapngPacket,
        _ options: inout OptionWriter,
        into out: inout [UInt8]
    ) throws(PcapngWriteError) {
        typealias Code = OptionCode.Packet
        try options.number(Code.flags, packet.flags.map { UInt64($0.rawValue) }, width: 4, into: &out)
        for hash in packet.hashes {
            try options.add(Code.hash, [hash.algorithm] + hash.value, into: &out)
        }
        try options.number(Code.dropCount, packet.dropCount, width: 8, into: &out)
        try options.number(Code.packetID, packet.packetID, width: 8, into: &out)
        try options.number(Code.queue, packet.queue.map(UInt64.init), width: 4, into: &out)
        for verdict in packet.verdicts {
            try options.add(Code.verdict, [verdict.type] + verdict.value, into: &out)
        }
        for process in packet.processes {
            var value: [UInt8] = []
            options.order.append(UInt64(process.processID), width: 4, to: &value)
            options.order.append(UInt64(process.threadID), width: 4, to: &value)
            try options.add(Code.processThread, value, into: &out)
        }
        try options.common(
            CommonOptions(comments: packet.comments, custom: packet.custom, others: packet.others),
            fields: Code.read,
            once: Code.once,
            into: &out
        )
    }
}
