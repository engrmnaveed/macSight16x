// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies one recording of packets.
public struct CaptureID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a capture identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
