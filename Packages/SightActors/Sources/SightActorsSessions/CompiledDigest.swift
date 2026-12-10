// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The SHA-256 digest of a data file the app bundles, written in the source and compiled into the app
/// (architecture §11.1). `Scripts/check` fails when the file and the digest written for it differ.
public struct CompiledDigest: Sendable {
    /// The file's path from the repository's root, where `Scripts/check` reads it.
    public let file: String

    /// The digest as `shasum -a 256` prints it: 64 lower-case hex digits.
    public let sha256: String

    /// An entry of `CompiledDigests`, both values written in the source.
    init(file: StaticString, sha256: StaticString) {
        self.init(file: file, sha256Text: sha256.description)
    }

    /// An entry whose digest text is any text. Only tests make one, to show that a digest that is not 64 lower-case
    /// hex digits vouches for nothing.
    init(file: StaticString, sha256Text: String) {
        self.file = file.description
        sha256 = sha256Text
    }

    /// The digest, or `nil` if `sha256` is not 64 lower-case hex digits. A test holds every compiled entry to that.
    public var digest: RegistryDigest? {
        let digits = Array(sha256.utf8)
        guard digits.count == 2 * RegistryDigest.byteCount else { return nil }
        var bytes: [UInt8] = []
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = Self.value(of: digits[index]), let low = Self.value(of: digits[index + 1]) else {
                return nil
            }
            bytes.append(high << 4 | low)
        }
        return RegistryDigest(bytes: bytes)
    }

    /// The value of one lower-case hex digit, or `nil`.
    private static func value(of digit: UInt8) -> UInt8? {
        switch digit {
        case UInt8(ascii: "0") ... UInt8(ascii: "9"): digit - UInt8(ascii: "0")
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
        default: nil
        }
    }
}
