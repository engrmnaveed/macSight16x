// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a reader has passed over without showing, and where and why it stopped: counts and fixed reasons only,
/// never anything from the file. A capture view shows these, so that nothing is skipped silently.
public struct PcapngReadReport: Sendable, Hashable, PubliclyLoggable {
    /// Blocks skipped by their length, by kind. A block is counted when, and only when, the reader skipped it unread
    /// and returned it as skipped: a kept block is not counted, nor a block refused before it was skipped.
    public struct SkippedBlocks: Sendable, Hashable, PubliclyLoggable {
        /// Simple packet blocks (type 3): packets this reader does not show.
        public internal(set) var simplePackets = 0
        /// Obsolete packet blocks (type 2): packets this reader does not show.
        public internal(set) var obsoletePackets = 0
        /// Name resolution blocks (type 4).
        public internal(set) var nameResolution = 0
        /// Interface statistics blocks (type 5).
        public internal(set) var interfaceStatistics = 0
        /// Decryption secrets blocks (type 10), never read.
        public internal(set) var decryptionSecrets = 0
        /// Custom blocks (types 0xBAD and 0x40000BAD).
        public internal(set) var custom = 0
        /// Blocks of the types the draft reserves for local use (high bit set).
        public internal(set) var localUse = 0
        /// Blocks of any other type.
        public internal(set) var other = 0

        /// All of them.
        public var total: Int {
            simplePackets + obsoletePackets + nameResolution + interfaceStatistics + decryptionSecrets + custom
                + localUse + other
        }

        /// Counts one skipped block of this type.
        mutating func count(_ type: UInt32) {
            switch type {
            case BlockType.simplePacket: simplePackets += 1
            case BlockType.obsoletePacket: obsoletePackets += 1
            case BlockType.nameResolution: nameResolution += 1
            case BlockType.interfaceStatistics: interfaceStatistics += 1
            case BlockType.decryptionSecrets: decryptionSecrets += 1
            case BlockType.customCopyable, BlockType.customNotCopyable: custom += 1
            case 0x8000_0000...: localUse += 1
            default: other += 1
            }
        }
    }

    /// Where reading stopped short, and why.
    public struct Stop: Sendable, Hashable, PubliclyLoggable {
        /// The offset in the file of the block that could not be read, or of the end for a section whose stated
        /// length was not its length.
        public let offset: Int
        /// Why.
        public let reason: PcapngReadError
    }

    /// Blocks skipped by their length, by kind, each counted when, and only when, it was returned as skipped.
    public internal(set) var skipped = SkippedBlocks()
    /// Section headers of a version this reader does not read. A section header the reader refuses (its framing,
    /// its byte-order magic or a negative stated length) is not counted here, only in `stop`.
    public internal(set) var unreadableSections = 0
    /// The bytes of those section headers and of every block walked in their sections, passed over unread.
    public internal(set) var unreadableSectionBytes = 0
    /// Where and why reading stopped short of the end; nil if it has not.
    public internal(set) var stop: Stop?
}
