// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The packets that may go to the sample file, held in memory until the truth is known. Nothing here is written until
/// `sample` has compared every packet with it.
struct HeldPackets {
    private struct Held {
        var packet: PcapngPacket
        var flow: FlowKey
        /// The process each published source named.
        var processes: [UInt32]
    }

    /// The most held, counting each packet's bytes and `overheadBytes` for keeping it.
    static let heldLimit = 8_388_608
    /// Far more than a packet's record, its one process option and its few labels take.
    static let overheadBytes = 1024
    /// What one held packet's own record takes. A growing list may have room for twice as many, which
    /// `overheadBytes` allows for.
    static let entryBytes = MemoryLayout<Held>.stride
    /// The largest sample file.
    static let mostFileBytes = 10_000_000

    /// `mostFileBytes`, but in a test.
    var fileLimit = HeldPackets.mostFileBytes
    private var packets: [Held] = []
    private var descriptions: [UInt32: PcapngInterface] = [:]
    private var order = PcapngByteOrder.littleEndian
    private var sections = 0
    private(set) var bytes = 0
    private(set) var notHeld: UInt64 = 0

    /// A description with only what reading its packets needs: not the interface's name, addresses or hardware.
    static func bare(_ interface: PcapngInterface) -> PcapngInterface {
        PcapngInterface(
            linkType: interface.linkType, snapLength: interface.snapLength,
            timestampResolution: interface.timestampResolution, timestampOffset: interface.timestampOffset
        )
    }

    mutating func startSection(_ order: PcapngByteOrder) {
        sections += 1
        if sections == 1 {
            self.order = order
        }
    }

    /// Holds a packet, if there is room, with only what is read of it: its bytes, its time, and of its options the
    /// ones the pcapng draft gives a fixed size, the first process option alone. A packet may come with hundreds of
    /// options; comments, custom options and those for local use, whose bytes nothing here can read, are left out.
    mutating func hold(_ packet: PcapngPacket, interface: PcapngInterface, flow: FlowKey, labels: PacketLabels) {
        let size = packet.data.count + Self.overheadBytes
        guard sections == 1, bytes + size <= Self.heldLimit else {
            notHeld += 1
            return
        }
        bytes += size
        let kept = PcapngPacket(
            interfaceID: packet.interfaceID, timestamp: packet.timestamp, originalLength: packet.originalLength,
            data: packet.data, flags: packet.flags, dropCount: packet.dropCount, packetID: packet.packetID,
            queue: packet.queue, processes: Array(packet.processes.prefix(1))
        )
        descriptions[packet.interfaceID] = interface
        packets.append(Held(packet: kept, flow: flow, processes: labels.entries.map(\.program.process)))
    }

    /// The sample file's bytes: the packets that are on a connection the truth lists and that no published source of
    /// labels ties to a process the truth does not list, and the interfaces they came from. Nil, with the reason in
    /// the record, when there is no file to write.
    func sample(_ truth: TruthIndex) -> (record: SampleRecord, bytes: [UInt8]?) {
        var record = SampleRecord(outcome: .nothingToWrite, notHeld: notHeld)
        // The places of the packets to write, and each interface's number in the file.
        var kept: [Int] = []
        var numbers: [UInt32: UInt32] = [:]
        var interfaces: [PcapngInterface] = []
        for (index, held) in packets.enumerated() {
            guard truth.owner(of: held.flow) != nil else {
                record.notOfLab += 1
                continue
            }
            guard held.processes.allSatisfy(truth.isOfLab) else {
                record.namedOtherwise += 1
                continue
            }
            guard let description = descriptions[held.packet.interfaceID] else {
                continue
            }
            if numbers[held.packet.interfaceID] == nil {
                numbers[held.packet.interfaceID] = UInt32(interfaces.count)
                interfaces.append(description)
            }
            kept.append(index)
        }
        guard !kept.isEmpty else {
            return (record, nil)
        }
        guard let bytes = file(of: interfaces, kept, numbers) else {
            record.outcome = .refused
            return (record, nil)
        }
        record.outcome = .written
        record.packets = UInt64(kept.count)
        record.bytes = UInt64(bytes.count)
        return (record, bytes)
    }

    /// The bytes of the file, or nil when the writer refuses a block or as soon as the file passes its limit.
    private func file(of interfaces: [PcapngInterface], _ kept: [Int], _ numbers: [UInt32: UInt32]) -> [UInt8]? {
        var output: [UInt8] = []
        // Made at its full size, so that it never grows by holding an old and a new copy at once.
        output.reserveCapacity(min(Self.fileRoom(holding: bytes), fileLimit + PcapngLimits.blockBytes))
        var writer = PcapngWriter()
        do throws(PcapngWriteError) {
            try writer.write(.section(PcapngSection(byteOrder: order)), into: &output)
            for interface in interfaces {
                try writer.write(.interface(interface), into: &output)
            }
            for index in kept {
                var packet = packets[index].packet
                packet.interfaceID = numbers[packet.interfaceID] ?? 0
                try writer.write(.packet(packet), into: &output)
                guard output.count <= fileLimit else {
                    return nil
                }
            }
        } catch {
            return nil
        }
        return output.count <= fileLimit ? output : nil
    }

    /// Room for a file of so much: a packet's `overheadBytes` are far more than its block needs beside its bytes, and
    /// an interface is only described for a packet that came from it.
    static func fileRoom(holding bytes: Int) -> Int {
        1024 + bytes
    }
}
