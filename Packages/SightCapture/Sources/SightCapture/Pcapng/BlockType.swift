// SPDX-License-Identifier: Apache-2.0

/// The block types this package reads or refuses to write, and the sizes of their fixed parts.
enum BlockType {
    static let sectionHeader: UInt32 = 0x0A0D_0D0A
    static let interfaceDescription: UInt32 = 0x0000_0001
    /// The obsolete packet block, which the specification says must not be written. What it holds is written as an
    /// enhanced packet.
    static let obsoletePacket: UInt32 = 0x0000_0002
    /// A packet of the section's first interface, with no time and no options.
    static let simplePacket: UInt32 = 0x0000_0003
    static let nameResolution: UInt32 = 0x0000_0004
    static let interfaceStatistics: UInt32 = 0x0000_0005
    static let enhancedPacket: UInt32 = 0x0000_0006
    /// A decryption secrets block: keys. Never kept by the reader and never written (hard rule 5).
    static let decryptionSecrets: UInt32 = 0x0000_000A
    /// A custom block a rewriter may copy.
    static let customCopyable: UInt32 = 0x0000_0BAD
    /// A custom block a rewriter must not copy (the draft, section 3.5.1).
    static let customNotCopyable: UInt32 = 0x4000_0BAD

    /// The block type and the length before the body.
    static let headerBytes = 8
    /// The length again after the body.
    static let trailerBytes = 4
    /// A block with an empty body.
    static let minimumBytes = 12
    /// A section header with no options: type, length, magic, versions, section length, length.
    static let sectionMinimumBytes = 28
    /// An interface description with no options: type, length, link type, reserved, snap length, length.
    static let interfaceMinimumBytes = 20
    /// An enhanced packet with no data and no options: type, length, interface, two timestamp halves, two lengths,
    /// length. An obsolete packet's fields take as many: two of them, the interface and the drops, share four bytes.
    static let packetMinimumBytes = 32
    /// A simple packet with no data: type, length, original length, length.
    static let simplePacketMinimumBytes = 16
    /// The most an obsolete packet block read whole may take. As an enhanced packet it takes up to 16 bytes more:
    /// its drops are an option of 12, and its option list may gain an end marker of 4.
    static let obsoletePacketMostBytes = PcapngLimits.blockBytes - 16

    /// Whether the writer must not write this type as an other block: the types it writes itself, the obsolete
    /// packet block, decryption secrets, type 0, and the patterns the specification reserves for spotting a file
    /// damaged by a text-mode transfer.
    static func isReservedForWriting(_ type: UInt32) -> Bool {
        switch type {
        case 0, sectionHeader, interfaceDescription, obsoletePacket, simplePacket, enhancedPacket, decryptionSecrets:
            true
        default:
            type & 0xFFFF_FF00 == 0x0A0D_0A00
                || type & 0x00FF_FFFF == 0x000A_0D0A
                || type & 0x00FF_FFFF == 0x000A_0D0D
                || type & 0xFFFF_FF00 == 0x0D0D_0A00
        }
    }
}
