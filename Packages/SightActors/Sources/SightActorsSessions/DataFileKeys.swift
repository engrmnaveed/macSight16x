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

    /// The keys of the slots that hold a sound key (`isSound`), as CryptoKit reads them. Any other slot, such as one
    /// cut short or one of 32 zero bytes, holds no key.
    var publicKeys: [Curve25519.Signing.PublicKey] {
        slots.filter(Self.isSound).compactMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
    }

    /// Whether no slot holds a usable key, so that no refreshed file can be used.
    public var isEmpty: Bool {
        publicKeys.isEmpty
    }
}

extension DataFileKeys {
    /// Whether a slot's bytes are a sound Ed25519 public key: 32 bytes, none of the encodings of a point of small
    /// order, and a y coordinate below the field prime.
    ///
    /// CryptoKit accepts every encoding of small order as a public key (macOS 27.2; **Verify** on macOS 26). With
    /// such a key, a signature that anyone can make without a private key, R an encoding of small order and S zero,
    /// can verify, so a slot holding one would let anyone sign a file. A slot of 32 zero bytes, which is what a
    /// placeholder would look like, is one of them.
    static func isSound(_ bytes: [UInt8]) -> Bool {
        bytes.count == 32 && hasCanonicalY(bytes) && !smallOrderEncodings.contains(bytes)
    }

    /// Whether the y coordinate an encoding holds is below the field prime p = 2^255 - 19, as RFC 8032 requires
    /// (section 5.1.3, step 1). The y coordinate is the low 255 bits, little-endian; the top bit is the sign of x.
    /// Only the 19 values from p to 2^255 - 1 are not below p: every one of their bits but the sign is set, except
    /// in the lowest byte, which is 0xED or more.
    static func hasCanonicalY(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 32 else { return false }
        let highBitsAllSet = bytes[31] & 0x7F == 0x7F && bytes[1 ... 30].allSatisfy { $0 == 0xFF }
        return !(highBitsAllSet && bytes[0] >= 0xED)
    }

    /// The fourteen encodings of a point of small order on edwards25519, public constants of the curve. Eight are
    /// canonical, one for each point of order 1, 2, 4 or 8; six are not: a point with x = 0 and the sign bit set, and
    /// y = p or y = p + 1 with either sign (the last four also fail `hasCanonicalY`).
    ///
    /// Sources: the curve and its encoding are RFC 8032, section 5.1; the eight points and the six non-canonical
    /// encodings are counted and constructed in H. de Valence, "It's 255:19AM. Do you know what your validation
    /// criteria are?" (2020); the test vectors of K. Chalkias, F. Garillot and V. Nikolaenko, "Taming the many EdDSAs"
    /// (SSR 2020) use two of them as public keys. The values were worked out from the curve equation, not copied from
    /// any library.
    static let smallOrderEncodings: [[UInt8]] = [
        // Order 1, the neutral point (0, 1), and the same with the sign bit set.
        encoding(0x01, 0x00, 0x00),
        encoding(0x01, 0x00, 0x80),
        // Order 2, the point (0, -1), y = p - 1, and the same with the sign bit set.
        encoding(0xEC, 0xFF, 0x7F),
        encoding(0xEC, 0xFF, 0xFF),
        // Order 4, the points (±sqrt(-1), 0): 32 zero bytes, and the same with the sign bit set.
        encoding(0x00, 0x00, 0x00),
        encoding(0x00, 0x00, 0x80),
        // The same y = 0 and y = 1 written as y = p and y = p + 1, with either sign.
        encoding(0xED, 0xFF, 0x7F),
        encoding(0xED, 0xFF, 0xFF),
        encoding(0xEE, 0xFF, 0x7F),
        encoding(0xEE, 0xFF, 0xFF),
        // Order 8: the two values of y of the four points of order 8, each with either sign.
        orderEightY[0],
        withSignBit(orderEightY[0]),
        orderEightY[1],
        withSignBit(orderEightY[1]),
    ]

    /// The two values of y of the points of order 8, little-endian, sign bit clear. They add up to p: each is the
    /// other's negative.
    private static let orderEightY: [[UInt8]] = [
        [
            0x26, 0xE8, 0x95, 0x8F, 0xC2, 0xB2, 0x27, 0xB0, 0x45, 0xC3, 0xF4, 0x89, 0xF2, 0xEF, 0x98, 0xF0,
            0xD5, 0xDF, 0xAC, 0x05, 0xD3, 0xC6, 0x33, 0x39, 0xB1, 0x38, 0x02, 0x88, 0x6D, 0x53, 0xFC, 0x05,
        ],
        [
            0xC7, 0x17, 0x6A, 0x70, 0x3D, 0x4D, 0xD8, 0x4F, 0xBA, 0x3C, 0x0B, 0x76, 0x0D, 0x10, 0x67, 0x0F,
            0x2A, 0x20, 0x53, 0xFA, 0x2C, 0x39, 0xCC, 0xC6, 0x4E, 0xC7, 0xFD, 0x77, 0x92, 0xAC, 0x03, 0x7A,
        ],
    ]

    /// Thirty-two bytes: `first`, then thirty of `middle`, then `last`.
    private static func encoding(_ first: UInt8, _ middle: UInt8, _ last: UInt8) -> [UInt8] {
        [first] + [UInt8](repeating: middle, count: 30) + [last]
    }

    /// The same encoding with the top bit, the sign of x, set.
    private static func withSignBit(_ bytes: [UInt8]) -> [UInt8] {
        bytes.enumerated().map { $0.offset == 31 ? $0.element | 0x80 : $0.element }
    }
}
