// SPDX-License-Identifier: Apache-2.0

import CryptoKit

/// The public keys a refreshed data file's signature is checked against: Ed25519 keys of 32 bytes, in two slots, so
/// that a new key can be added before the old one is retired.
///
/// Only public halves are ever written here. The private keys are the project owner's, kept outside the repository,
/// and only the release job signs with them (security-privacy §8).
public struct DataFileKeys: Sendable {
    /// The keys compiled into this build: both slots are empty. The owner supplies the public key before M6, which is
    /// a human gate (roadmap §4); until then no refreshed file is ever used, and the bundled copy always is.
    public static let compiled = DataFileKeys(nil, nil)

    /// The bytes of each slot that holds something.
    let slots: [[UInt8]]

    /// Keys in a first and a second slot, either of them empty. Only the compiled keys and tests make them.
    init(_ first: [UInt8]?, _ second: [UInt8]?) {
        slots = [first, second].compactMap(\.self)
    }

    /// The keys of the slots whose bytes CryptoKit accepts as an Ed25519 public key. A slot whose bytes are not one,
    /// such as a key cut short, holds no key.
    var publicKeys: [Curve25519.Signing.PublicKey] {
        slots.compactMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
    }

    /// Whether no slot holds a usable key, so that no refreshed file can be used.
    public var isEmpty: Bool {
        publicKeys.isEmpty
    }
}
