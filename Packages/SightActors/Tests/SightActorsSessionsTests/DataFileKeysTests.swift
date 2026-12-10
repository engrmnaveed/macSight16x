// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import Testing

/// Values a key slot must not count as a key. They are public constants of the curve, not keys of anyone's.
///
/// The fourteen encodings of a point of small order on edwards25519: eight canonical, one for each point of order 1,
/// 2, 4 or 8, and six not (x = 0 with the sign bit set, and y = p or p + 1). They were computed from the curve
/// equation and the encoding of RFC 8032, section 5.1; the counts and the non-canonical construction are those of
/// H. de Valence, "It's 255:19AM. Do you know what your validation criteria are?" (2020), and the test vectors of
/// K. Chalkias, F. Garillot and V. Nikolaenko, "Taming the many EdDSAs" (SSR 2020) use two of them as public keys.
enum WeakEncodings {
    static let smallOrder: [String] = [
        // Canonical: order 1, order 2, order 4 (two), order 8 (four).
        "0100000000000000000000000000000000000000000000000000000000000000",
        "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "0000000000000000000000000000000000000000000000000000000000000000",
        "0000000000000000000000000000000000000000000000000000000000000080",
        "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05",
        "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc85",
        "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a",
        "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac03fa",
        // Not canonical: x = 0 with the sign bit set (y = 1 and y = p - 1), and y = p and y = p + 1 with either sign.
        "0100000000000000000000000000000000000000000000000000000000000080",
        "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
        "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
        "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
    ]

    /// Every encoding whose y is p = 2^255 - 19 or more, with either sign: the 19 values from p to 2^255 - 1. Their
    /// lowest byte is 0xED to 0xFF and every other bit but the sign is set (RFC 8032, section 5.1.3, step 1).
    static let yNotBelowPrime: [[UInt8]] = (0xED ... 0xFF).flatMap { (low: UInt8) in
        [0x7F, 0xFF].map { (top: UInt8) in [low] + [UInt8](repeating: 0xFF, count: 30) + [top] }
    }

    static func bytes(_ hex: String) -> [UInt8] {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index ..< next], radix: 16)!)
            index = next
        }
        return bytes
    }

    static var all: [[UInt8]] {
        smallOrder.map(bytes) + yNotBelowPrime
    }

    /// Signatures anyone can make without a key: R an encoding of small order and S zero. With a key of small order,
    /// a verifier that accepts such a key may accept one of them.
    static var forgedSignatures: [[UInt8]] {
        smallOrder.map { bytes($0) + [UInt8](repeating: 0, count: 32) }
    }
}

@Suite("Which key slots hold a key")
struct DataFileKeysTests {
    static let bundled = AgentsFile.bundled(AgentsFile.bytes(sequence: 3))
    /// An attacker's own registry, newer than anything used.
    static let attackerFile = AgentsFile.bytes(sequence: 99, name: "Example Attacker", team: "EXAMPLETM9")

    @Test func `the refused values are fourteen of small order and the 38 whose y is not below the prime`() {
        let all = WeakEncodings.all

        #expect(WeakEncodings.smallOrder.count == 14)
        #expect(Set(WeakEncodings.smallOrder).count == 14)
        #expect(WeakEncodings.yNotBelowPrime.count == 38)
        #expect(all.allSatisfy { $0.count == 32 })
        #expect(all.contains([UInt8](repeating: 0, count: 32)))
        #expect(Set(DataFileKeys.smallOrderEncodings) == Set(WeakEncodings.smallOrder.map(WeakEncodings.bytes)))
    }

    @Test(arguments: WeakEncodings.all)
    func `a slot holding a refused value holds no key, alone or beside another refused value`(_ value: [UInt8]) {
        #expect(!DataFileKeys.isSound(value))
        #expect(DataFileKeys(value, nil).isEmpty)
        #expect(DataFileKeys(nil, value).isEmpty)
        #expect(DataFileKeys(value, WeakEncodings.bytes(WeakEncodings.smallOrder[0])).isEmpty)
    }

    @Test(arguments: WeakEncodings.smallOrder.map(WeakEncodings.bytes))
    func `with a slot of small order, no forged signature gets an attacker's file used`(_ value: [UInt8]) {
        for forged in WeakEncodings.forgedSignatures {
            let offer = RefreshedDataFile(bytes: Self.attackerFile, signature: forged)
            let choice = chooseAgents(bundled: Self.bundled, refreshed: offer, keys: DataFileKeys(value, nil))
            #expect(choice.outcome == .refreshedNoKey)
            #expect(choice.inUse?.identity.sequence == 3)
            #expect(DataFileSignature.check(
                forged,
                over: Self.attackerFile,
                as: .agents,
                keys: DataFileKeys(value, nil)
            )
                == .noKey)
        }
    }

    @Test func `a sound key beside a refused value still vouches, and forged signatures still fail`() {
        let key = ThrowawayKey()
        for value in WeakEncodings.all {
            let keys = DataFileKeys(value, key.publicBytes)
            #expect(chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(Self.attackerFile), keys: keys)
                .outcome == .refreshed)
            for forged in WeakEncodings.forgedSignatures {
                let offer = RefreshedDataFile(bytes: Self.attackerFile, signature: forged)
                #expect(chooseAgents(bundled: Self.bundled, refreshed: offer, keys: keys).outcome
                    == .refreshedNotVerified)
            }
        }
    }

    @Test func `the y coordinate is refused from the prime up, and read below it, whatever the sign`() {
        // p - 1 and p - 2, either sign: below the prime.
        let below = [0xEC, 0xEB].flatMap { (low: UInt8) in
            [0x7F, 0xFF].map { (top: UInt8) in [low] + [UInt8](repeating: 0xFF, count: 30) + [top] }
        }
        // One bit clear anywhere above the lowest byte makes y far below the prime.
        let ones = [UInt8](repeating: 0xFF, count: 29)
        let lower: [[UInt8]] = [
            [0xFF] + ones + [0xFE, 0x7F],
            [0xFF, 0xFE] + ones + [0x7F],
            [0xFF, 0xFF] + ones + [0x3F],
        ]

        #expect(WeakEncodings.yNotBelowPrime.allSatisfy { !DataFileKeys.hasCanonicalY($0) })
        #expect(below.allSatisfy(DataFileKeys.hasCanonicalY))
        #expect(lower.allSatisfy(DataFileKeys.hasCanonicalY))
        #expect(!DataFileKeys.hasCanonicalY([UInt8](repeating: 0, count: 31)))
    }

    @Test func `real keys are sound`() {
        for _ in 0 ..< 200 {
            let key = ThrowawayKey()
            #expect(DataFileKeys.isSound(key.publicBytes))
            #expect(!key.keys.isEmpty)
        }
    }

    @Test func `every compiled slot is empty or holds a sound key`() {
        #expect(DataFileKeys.compiled.slots.allSatisfy(DataFileKeys.isSound))
        #expect(DataFileKeys.compiled.slots.allSatisfy { !WeakEncodings.all.contains($0) })
        #expect(DataFileKeys.compiled.slots.count <= 2)
    }
}
