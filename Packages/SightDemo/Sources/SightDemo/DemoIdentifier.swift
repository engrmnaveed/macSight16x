// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifiers for sample records that are the same on every launch.
enum DemoIdentifier {
    /// The kinds of record that get an identifier, so two kinds never share one.
    enum Kind: UInt8 {
        case connection = 1
        case actor = 2
        case destination = 3
        case volume = 4
        case session = 5
        case hold = 6
        case scope = 7
        case project = 8
        case reviewItem = 9
    }

    /// A UUID made from a kind and a position. Version 8 (custom) with the RFC 9562 variant, so it reads as a
    /// valid UUID and cannot collide with a random one.
    static func uuid(_ kind: Kind, _ index: Int) -> UUID {
        UUID(uuid: (
            0x16, 0x5D, 0xE3, 0x00,
            0x00, kind.rawValue,
            0x80, 0x00,
            0x80, 0x00,
            0x00, 0x00,
            UInt8(truncatingIfNeeded: index >> 24),
            UInt8(truncatingIfNeeded: index >> 16),
            UInt8(truncatingIfNeeded: index >> 8),
            UInt8(truncatingIfNeeded: index)
        ))
    }
}
