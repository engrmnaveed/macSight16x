// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import SightActorsCore

public extension RegistryDigest {
    /// The SHA-256 digest of these bytes, computed with CryptoKit. `nil` only if CryptoKit gave other than 32 bytes,
    /// which SHA-256 never does.
    static func sha256(of bytes: [UInt8]) -> RegistryDigest? {
        RegistryDigest(bytes: Array(SHA256.hash(data: bytes)))
    }
}
