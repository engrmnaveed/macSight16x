// SPDX-License-Identifier: Apache-2.0

/// Writes pcapng blocks as bytes, refusing only a block its own reader would refuse or read back differently.
///
/// It writes the format of the IETF draft "PCAP Now Generic (pcapng) Capture File Format"
/// (draft-ietf-opsawg-pcapng-06): version 1.0 section headers in the byte order each section names, interface
/// descriptions, enhanced packets and other blocks kept whole, each with its options, padding of zeros, and an
/// end-of-options marker after any option list; and a packet with no time as a simple packet, which has no options.
/// What the reader accepted it writes back as it was, leniencies included (architecture §10.1), but for two things. It
/// leaves out what the reader marked to be left out, such as a custom option or block that says not to copy it. And a
/// packet read from an obsolete packet block, which must not be written, it writes as an enhanced one. It keeps no
/// bytes itself: each block is appended to the caller's output, which the caller may write out and empty as it goes,
/// so a capture of any length is written in pieces.
public struct PcapngWriter: Sendable {
    /// The byte order of the section being written; nil before the first section header.
    private var order: PcapngByteOrder?
    /// How many interfaces the section being written has described.
    private var interfaces = 0
    /// The first of them, which every simple packet is on.
    private var firstInterface: PcapngPacketContext?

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
            interfaces = 0
            firstInterface = nil
        case let .interface(interface):
            interfaces += 1
            firstInterface = firstInterface ?? PcapngPacketContext(interface: interface)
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
            guard interfaces < PcapngLimits.interfacesPerSection else { throw .tooManyInterfaces }
            try BlockEncoder.interface(interface, order: order, into: &output)
        case let .packet(packet):
            guard Int(packet.interfaceID) < interfaces, let firstInterface else { throw .unknownInterface }
            try BlockEncoder.packet(packet, firstInterface: firstInterface, order: order, into: &output)
        case let .other(other):
            try BlockEncoder.other(other, order: order, into: &output)
        }
    }
}
