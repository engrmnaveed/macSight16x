// SPDX-License-Identifier: Apache-2.0

import CryptoKit

/// The detached signature that vouches for a refreshed data file (architecture §11): Ed25519, 64 bytes, made only by
/// the release job, over a fixed label, the file's kind and the file's exact bytes, and checked before anything
/// parses the file.
public enum DataFileSignature {
    /// What checking a signature found.
    public enum Check: Sendable, Hashable {
        /// No slot holds a usable key, so nothing can be checked.
        case noKey
        /// The signature is not one of the keys' over this file as a file of this kind.
        case notVerified
        /// One of the keys signed this file as a file of this kind.
        case verified
    }

    /// The text every signed message starts with, so that a signature over a data file is never also a signature
    /// over anything else made with the same key. It names no product, so that it never changes with one; another
    /// format of message would get another label.
    public static let label = Array("data-file-signature-v1".utf8)

    /// The exact bytes a signature is made over: the label, a zero byte, the kind's name, a zero byte, then the file's
    /// bytes exactly as they are. Neither the label nor a kind's name holds a zero byte, so the message has one
    /// reading, and a signature made for one kind is not one for another.
    public static func message(for file: [UInt8], as kind: DataFileKind) -> [UInt8] {
        label + [0] + kind.name + [0] + file
    }

    /// Checks a signature over a file as a file of this kind against each key. CryptoKit decides: a signature of any
    /// length but 64 bytes, over other bytes or by another key does not verify.
    static func check(_ signature: [UInt8], over file: [UInt8], as kind: DataFileKind, keys: DataFileKeys) -> Check {
        let publicKeys = keys.publicKeys
        guard !publicKeys.isEmpty else { return .noKey }
        let message = message(for: file, as: kind)
        return publicKeys.contains { $0.isValidSignature(signature, for: message) } ? .verified : .notVerified
    }
}
