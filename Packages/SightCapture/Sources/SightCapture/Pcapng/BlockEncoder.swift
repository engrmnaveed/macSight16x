// SPDX-License-Identifier: Apache-2.0

/// Appends one block's bytes, after checking that a reader would read it back as it is.
///
/// Each block's options are planned and its whole length worked out first, so a block too large to write is refused
/// before any of its bytes is copied.
enum BlockEncoder {
    /// A section header: version 1.0, its section length not stated, then its options.
    static func section(_ section: PcapngSection, into output: inout [UInt8]) throws(PcapngWriteError) {
        typealias Code = OptionCode.Section
        let order = section.byteOrder
        var plan = OptionPlan(order: order)
        try plan.text(Code.hardware, section.hardware)
        try plan.text(Code.operatingSystem, section.operatingSystem)
        try plan.text(Code.application, section.application)
        let common = CommonOptions(comments: section.comments, custom: section.custom, others: section.others)
        try plan.common(common, fields: Code.read, once: Code.once)
        let length = try fitting(BlockType.sectionMinimumBytes + plan.byteCount)
        start(BlockType.sectionHeader, length: length, order: order, into: &output)
        order.append(UInt64(PcapngByteOrder.magic), width: 4, to: &output)
        order.append(1, width: 2, to: &output)
        order.append(0, width: 2, to: &output)
        // All ones is -1: the writer streams, so it cannot know the section's length.
        order.append(UInt64.max, width: 8, to: &output)
        plan.write(into: &output)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// An interface description: link type, zero, snapshot length, then its options.
    static func interface(
        _ interface: PcapngInterface,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        try check(interface)
        var plan = OptionPlan(order: order)
        try interfaceOptions(interface, into: &plan)
        let length = try fitting(BlockType.interfaceMinimumBytes + plan.byteCount)
        start(BlockType.interfaceDescription, length: length, order: order, into: &output)
        order.append(UInt64(interface.linkType.rawValue), width: 2, to: &output)
        order.append(0, width: 2, to: &output)
        order.append(UInt64(interface.snapLength), width: 4, to: &output)
        plan.write(into: &output)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// A packet: a simple one if it has no time, or else an enhanced one, which is the interface, timestamp and
    /// lengths, the data padded to four bytes, then the options. Its lengths are written as they are, so a packet
    /// read from a file is written back the same.
    static func packet(
        _ packet: PcapngPacket,
        firstInterface: PcapngPacketContext,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        guard let timestamp = packet.timestamp else {
            try simplePacket(packet, firstInterface: firstInterface, order: order, into: &output)
            return
        }
        try check(packet)
        var plan = OptionPlan(order: order)
        try packetOptions(packet, into: &plan)
        let captured = packet.data.count
        let length = try fitting(BlockType.packetMinimumBytes + OptionPlan.padded(captured) + plan.byteCount)
        start(BlockType.enhancedPacket, length: length, order: order, into: &output)
        order.append(UInt64(packet.interfaceID), width: 4, to: &output)
        order.append(timestamp >> 32, width: 4, to: &output)
        order.append(timestamp & 0xFFFF_FFFF, width: 4, to: &output)
        order.append(UInt64(captured), width: 4, to: &output)
        order.append(UInt64(packet.originalLength), width: 4, to: &output)
        output.append(contentsOf: packet.data.untrusted)
        OptionPlan.pad(captured, into: &output)
        plan.write(into: &output)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// A simple packet: the original length, then the data padded to four bytes. The block has no place for anything
    /// else, so a packet that has more, or whose data is not as long as the first interface keeps, is refused.
    private static func simplePacket(
        _ packet: PcapngPacket,
        firstInterface: PcapngPacketContext,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        let original = packet.originalLength
        let held = PcapngPacket(interfaceID: 0, timestamp: nil, originalLength: original, data: packet.data)
        let captured = packet.data.count
        guard packet == held, captured == firstInterface.keptLength(of: original) else { throw .notSimplePacket }
        let length = try fitting(BlockType.simplePacketMinimumBytes + OptionPlan.padded(captured))
        start(BlockType.simplePacket, length: length, order: order, into: &output)
        order.append(UInt64(original), width: 4, to: &output)
        output.append(contentsOf: packet.data.untrusted)
        OptionPlan.pad(captured, into: &output)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// Another block, written as it was kept, or nothing for a block read from a file that says not to copy it.
    static func other(
        _ other: PcapngOtherBlock,
        order: PcapngByteOrder,
        into output: inout [UInt8]
    ) throws(PcapngWriteError) {
        guard !other.isLeftOutOfRewrites else { return }
        guard !BlockType.isReservedForWriting(other.blockType) else { throw .reservedBlockType }
        guard case let .kept(body) = other.content else { throw .otherBlockWithoutBody }
        guard body.count % 4 == 0 else { throw .bodyNotAligned }
        let length = try fitting(BlockType.minimumBytes + body.count)
        start(other.blockType, length: length, order: order, into: &output)
        output.append(contentsOf: body.untrusted)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// The block's length, if it is no more than `PcapngLimits.blockBytes`.
    private static func fitting(_ length: Int) throws(PcapngWriteError) -> Int {
        guard length <= PcapngLimits.blockBytes else { throw .blockTooLarge }
        return length
    }

    /// Appends a block's type and length.
    private static func start(_ type: UInt32, length: Int, order: PcapngByteOrder, into output: inout [UInt8]) {
        order.append(UInt64(type), width: 4, to: &output)
        order.append(UInt64(length), width: 4, to: &output)
    }

    /// Refuses interface options the reader would refuse or read as something else.
    private static func check(_ interface: PcapngInterface) throws(PcapngWriteError) {
        for entry in interface.ipv4Addresses {
            guard entry.address.family == .ipv4, entry.netmask.family == .ipv4 else { throw .badOptionValue }
        }
        for entry in interface.ipv6Addresses {
            guard entry.address.family == .ipv6 else { throw .badOptionValue }
        }
        guard interface.macAddress.map({ $0.count == 6 }) ?? true,
              interface.euiAddress.map({ $0.count == 8 }) ?? true
        else { throw .badOptionValue }
    }

    /// Refuses packet options the reader would refuse.
    private static func check(_ packet: PcapngPacket) throws(PcapngWriteError) {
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
        into plan: inout OptionPlan
    ) throws(PcapngWriteError) {
        typealias Code = OptionCode.Interface
        try plan.text(Code.name, interface.name)
        try plan.text(Code.description, interface.interfaceDescription)
        for entry in interface.ipv4Addresses {
            try plan.add(Code.ipv4Address, head: entry.address.octets + entry.netmask.octets)
        }
        for entry in interface.ipv6Addresses {
            try plan.add(Code.ipv6Address, head: entry.address.octets + [entry.prefixLength])
        }
        if let mac = interface.macAddress {
            try plan.add(Code.macAddress, body: mac)
        }
        if let eui = interface.euiAddress {
            try plan.add(Code.euiAddress, body: eui)
        }
        try plan.number(Code.speed, interface.speed, width: 8)
        try plan.number(Code.timestampResolution, interface.timestampResolution.map { UInt64($0.rawValue) }, width: 1)
        try plan.text(Code.operatingSystem, interface.operatingSystem)
        try plan.number(Code.frameCheckLength, interface.frameCheckLength.map(UInt64.init), width: 1)
        try plan.number(Code.timestampOffset, interface.timestampOffset.map { UInt64(bitPattern: $0) }, width: 8)
        try plan.text(Code.hardware, interface.hardware)
        try plan.number(Code.transmitSpeed, interface.transmitSpeed, width: 8)
        try plan.number(Code.receiveSpeed, interface.receiveSpeed, width: 8)
        try plan.text(Code.timeZoneName, interface.timeZoneName)
        let common = CommonOptions(comments: interface.comments, custom: interface.custom, others: interface.others)
        try plan.common(common, fields: Code.read, once: Code.once)
    }

    private static func packetOptions(_ packet: PcapngPacket, into plan: inout OptionPlan) throws(PcapngWriteError) {
        typealias Code = OptionCode.Packet
        try plan.number(Code.flags, packet.flags.map { UInt64($0.rawValue) }, width: 4)
        for hash in packet.hashes {
            try plan.add(Code.hash, head: [hash.algorithm], body: hash.value)
        }
        try plan.number(Code.dropCount, packet.dropCount, width: 8)
        try plan.number(Code.packetID, packet.packetID, width: 8)
        try plan.number(Code.queue, packet.queue.map(UInt64.init), width: 4)
        for verdict in packet.verdicts {
            try plan.add(Code.verdict, head: [verdict.type], body: verdict.value)
        }
        for process in packet.processes {
            var head: [UInt8] = []
            plan.order.append(UInt64(process.processID), width: 4, to: &head)
            plan.order.append(UInt64(process.threadID), width: 4, to: &head)
            try plan.add(Code.processThread, head: head)
        }
        let common = CommonOptions(comments: packet.comments, custom: packet.custom, others: packet.others)
        try plan.common(common, fields: Code.read, once: Code.once)
    }
}
