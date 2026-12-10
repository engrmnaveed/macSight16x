// SPDX-License-Identifier: Apache-2.0

/// Writes pcapng blocks as bytes, refusing any block the reader would refuse or read back differently.
///
/// It writes the format of the IETF draft "PCAP Now Generic (pcapng) Capture File Format"
/// (draft-ietf-opsawg-pcapng-06): version 1.0 section headers in the byte order each section names, interface
/// descriptions, enhanced packets and other blocks kept whole, each with its options, padding of zeros, and an
/// end-of-options marker after any option list. It keeps no bytes itself: each block is appended to the caller's
/// output, which the caller may write out and empty as it goes, so a capture of any length is written in pieces.
public struct PcapngWriter: Sendable {
    /// The byte order of the section being written; nil before the first section header.
    private var order: PcapngByteOrder?
    /// The interfaces of the section being written, numbered from zero.
    private var interfaces: [PcapngPacketContext] = []

    /// A writer that has written nothing yet. Its first block must be a section header.
    public init() {}

    /// Appends the block's bytes to `output`, or refuses it and leaves `output` and the writer as they were.
    public mutating func write(_ block: PcapngBlock, into output: inout [UInt8]) throws(PcapngWriteError) {
        let start = output.count
        do throws(PcapngWriteError) {
            try encode(block, into: &output)
        } catch {
            output.removeSubrange(start...)
            throw error
        }
        switch block {
        case let .section(section):
            order = section.byteOrder
            interfaces.removeAll()
        case let .interface(interface):
            interfaces.append(PcapngPacketContext(interface: interface))
        case .packet, .other:
            break
        }
    }

    /// The bytes of a whole file of these blocks, the first of which must be a section header.
    public static func bytes(of blocks: some Sequence<PcapngBlock>) throws(PcapngWriteError) -> [UInt8] {
        var writer = PcapngWriter()
        var output: [UInt8] = []
        for block in blocks {
            try writer.write(block, into: &output)
        }
        return output
    }

    private func encode(_ block: PcapngBlock, into output: inout [UInt8]) throws(PcapngWriteError) {
        if case let .section(section) = block {
            try BlockEncoder.section(section, into: &output)
            return
        }
        guard let order else { throw .noSection }
        switch block {
        case .section:
            break
        case let .interface(interface):
            guard interfaces.count < PcapngLimits.interfacesPerSection else { throw .tooManyInterfaces }
            try BlockEncoder.interface(interface, order: order, into: &output)
        case let .packet(packet):
            let index = Int(packet.interfaceID)
            guard index < interfaces.count else { throw .unknownInterface }
            try BlockEncoder.packet(packet, context: interfaces[index], order: order, into: &output)
        case let .other(other):
            try BlockEncoder.other(other, order: order, into: &output)
        }
    }
}
