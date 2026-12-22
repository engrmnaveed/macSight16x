// SPDX-License-Identifier: Apache-2.0

/// One block of a pcapng file, as the reader returns it and the writer takes it.
public enum PcapngBlock: Sendable, Hashable, Codable {
    /// A section header, which starts a section.
    case section(PcapngSection)
    /// An interface description, numbered from zero in its section.
    case interface(PcapngInterface)
    /// A packet, of an enhanced, a simple or an obsolete packet block.
    case packet(PcapngPacket)
    /// Any other block, skipped or kept whole.
    case other(PcapngOtherBlock)
}
