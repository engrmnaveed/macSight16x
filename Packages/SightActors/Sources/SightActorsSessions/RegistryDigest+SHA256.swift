// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import SightActorsCore

extension RegistryDigest {
    /// The SHA-256 digest of these bytes, computed with CryptoKit. `nil` only if CryptoKit gave other than 32 bytes,
    /// which SHA-256 never does. Inside this module only, and used by tests: outside it, a digest that a caller
    /// computed from bytes would vouch for those bytes, which only the build's compiled entry may do.
    static func sha256(of bytes: [UInt8]) -> RegistryDigest? {
        RegistryDigest(bytes: Array(SHA256.hash(data: bytes)))
    }
}
