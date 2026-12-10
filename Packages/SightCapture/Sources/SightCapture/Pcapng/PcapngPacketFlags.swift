// SPDX-License-Identifier: Apache-2.0

/// The flags word of a packet's `epb_flags` option: its direction, how it was received, and link-layer errors.
///
/// Bit 0 is the least significant. Bits 0 and 1 are the direction, 2 to 4 the reception type, 5 to 8 the length of
/// the frame check sequence in bytes, 9 to 11 checksum and offload notes, 12 to 15 reserved, and 16 to 31 link-layer
/// errors. The reader keeps the word as it was written; the writer refuses one with a reserved bit set.
public struct PcapngPacketFlags: RawRepresentable, Sendable, Hashable, Codable {
    /// Which way a packet went, as the flags word states it.
    public enum Direction: Sendable, Hashable, Codable, CaseIterable {
        /// The word does not say.
        case notStated
        /// Received.
        case inbound
        /// Sent.
        case outbound
        /// Both direction bits are set, which the specification does not define.
        case undefined
    }

    /// The flags word.
    public let rawValue: UInt32

    /// Wraps a flags word.
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// A flags word that states only a direction.
    public init(direction: Direction) {
        switch direction {
        case .notStated: rawValue = 0
        case .inbound: rawValue = 1
        case .outbound: rawValue = 2
        case .undefined: rawValue = 3
        }
    }

    /// Which way the packet went.
    public var direction: Direction {
        switch rawValue & 0b11 {
        case 1: .inbound
        case 2: .outbound
        case 3: .undefined
        default: .notStated
        }
    }

    /// The reception type, 0 to 7: 0 not stated, 1 unicast, 2 multicast, 3 broadcast, 4 promiscuous.
    public var receptionType: UInt8 {
        UInt8(truncatingIfNeeded: rawValue >> 2) & 0b111
    }

    /// The length of the frame check sequence in bytes, 0 when not stated.
    public var frameCheckLength: UInt8 {
        UInt8(truncatingIfNeeded: rawValue >> 5) & 0b1111
    }

    /// Whether any of bits 12 to 15, which the specification reserves and says must be zero, is set.
    public var hasReservedBits: Bool {
        rawValue & 0xF000 != 0
    }

    /// The link-layer error bits, 16 to 31, shifted down.
    public var linkLayerErrors: UInt16 {
        UInt16(truncatingIfNeeded: rawValue >> 16)
    }
}
