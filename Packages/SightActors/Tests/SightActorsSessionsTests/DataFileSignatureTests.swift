// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import SightActorsCore
@testable import SightActorsSessions
import Testing

@Suite("The signature over a data file")
struct DataFileSignatureTests {
    static let file = AgentsFile.bytes(sequence: 2)

    @Test func `the signed bytes are the label, a zero byte, the kind, a zero byte and the file exactly`() {
        let expected = Array("data-file-signature-v1".utf8) + [0x00] + Array("agents".utf8) + [0x00] + Self.file

        #expect(DataFileSignature.label == Array("data-file-signature-v1".utf8))
        #expect(DataFileSignature.message(for: Self.file, as: .agents) == expected)
        #expect(DataFileSignature.message(for: [], as: .agents) == Array("data-file-signature-v1\0agents\0".utf8))
    }

    @Test func `a signature over the signed bytes verifies, with either slot`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.file)

        #expect(signature.count == 64)
        #expect(DataFileSignature.check(signature, over: Self.file, as: .agents, keys: key.keys) == .verified)
        #expect(DataFileSignature.check(
            signature,
            over: Self.file,
            as: .agents,
            keys: DataFileKeys(nil, key.publicBytes)
        ) == .verified)
        #expect(DataFileSignature.check(
            signature,
            over: Self.file,
            as: .agents,
            keys: DataFileKeys(ThrowawayKey().publicBytes, key.publicBytes)
        ) == .verified)
    }

    @Test func `a signature over other bytes does not verify`() {
        let key = ThrowawayKey()
        let messages = [
            // The file alone, with no label or kind.
            Self.file,
            // The label and the kind with no zero bytes between them.
            Array("data-file-signature-v1agents".utf8) + Self.file,
            // Another label.
            Array("data-file-signature-v2\0agents\0".utf8) + Self.file,
            // Another file.
            DataFileSignature.message(for: AgentsFile.bytes(sequence: 3), as: .agents),
            // The file and a byte more.
            DataFileSignature.message(for: Self.file + [0x20], as: .agents),
        ]

        for message in messages {
            let signature = key.sign(message: message)
            #expect(DataFileSignature.check(signature, over: Self.file, as: .agents, keys: key.keys) == .notVerified)
        }
    }

    @Test func `a file signed as one kind does not verify as another`() {
        let key = ThrowawayKey()
        let other = DataFileKind("destinations")
        let example = ExampleFile.kind

        #expect(DataFileSignature.check(key.sign(Self.file), over: Self.file, as: other, keys: key.keys)
            == .notVerified)
        #expect(DataFileSignature.check(key.sign(Self.file), over: Self.file, as: example, keys: key.keys)
            == .notVerified)
        #expect(DataFileSignature.check(key.sign(Self.file, as: other), over: Self.file, as: .agents, keys: key.keys)
            == .notVerified)
        #expect(DataFileSignature.check(key.sign(Self.file, as: other), over: Self.file, as: other, keys: key.keys)
            == .verified)
    }

    @Test func `a signature by a key in neither slot does not verify`() {
        let signer = ThrowawayKey()
        let keys = DataFileKeys(ThrowawayKey().publicBytes, ThrowawayKey().publicBytes)

        #expect(DataFileSignature.check(signer.sign(Self.file), over: Self.file, as: .agents, keys: keys)
            == .notVerified)
    }

    @Test func `a signature cut short, made longer, empty or doubled does not verify`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.file)
        let changed = [
            Array(signature.prefix(63)),
            signature + [0],
            [],
            signature + signature,
            Array(signature.prefix(32)),
        ]

        for bad in changed {
            #expect(DataFileSignature.check(bad, over: Self.file, as: .agents, keys: key.keys) == .notVerified)
        }
    }

    @Test func `a file or a signature with any one bit changed does not verify`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.file)
        var refused = 0

        for index in Self.file.indices {
            for bit in 0 ..< 8 {
                var file = Self.file
                file[index] ^= UInt8(1) << bit
                refused += DataFileSignature.check(signature, over: file, as: .agents, keys: key.keys) == .notVerified
                    ? 1 : 0
            }
        }
        for index in signature.indices {
            for bit in 0 ..< 8 {
                var changed = signature
                changed[index] ^= UInt8(1) << bit
                refused += DataFileSignature.check(changed, over: Self.file, as: .agents, keys: key.keys)
                    == .notVerified ? 1 : 0
            }
        }

        #expect(refused == (Self.file.count + signature.count) * 8)
    }

    @Test func `with no usable key nothing verifies`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.file)
        let cut = [Array(key.publicBytes.prefix(31)), key.publicBytes + [0], [], Array(key.publicBytes.prefix(16))]

        #expect(DataFileKeys.compiled.isEmpty)
        #expect(DataFileSignature.check(signature, over: Self.file, as: .agents, keys: .compiled) == .noKey)
        #expect(DataFileSignature.check(signature, over: Self.file, as: .agents, keys: DataFileKeys(nil, nil))
            == .noKey)
        for slot in cut {
            let keys = DataFileKeys(slot, nil)
            #expect(keys.isEmpty)
            #expect(DataFileSignature.check(signature, over: Self.file, as: .agents, keys: keys) == .noKey)
            // A key cut short in one slot does not stop the other slot's key from being used.
            #expect(DataFileSignature.check(signature, over: Self.file, as: .agents, keys: DataFileKeys(
                slot,
                key.publicBytes
            )) == .verified)
        }
    }

    @Test func `every kind is in the one list, its name lower-case ASCII letters, and no two alike`() {
        let all = DataFileKind.all

        for kind in all {
            #expect(!kind.name.isEmpty)
            #expect(kind.name.allSatisfy { (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains($0) }, "\(kind)")
            #expect(kind.description.utf8.elementsEqual(kind.name))
        }
        #expect(Set(all.map(\.name)).count == all.count)
        #expect(Set(all).count == all.count)
        // Each kind of file the app reads is in the list.
        #expect(all.contains(.agents))
        #expect(all.contains(AgentRegistry.kind))
    }

    @Test func `the agents kind is the registry's own`() {
        #expect(DataFileKind.agents.description == AgentRegistry.fileKind)
        #expect(AgentRegistry.kind == .agents)
        #expect(AgentRegistry.byteLimit == RegistryLimits.fileBytes)
    }
}

@Suite("The SHA-256 digest of a data file")
struct DataFileDigestTests {
    @Test func `the digest is CryptoKit's SHA-256 of the bytes`() {
        // The digest of "abc" in FIPS 180-2, appendix B.1.
        let expected: [UInt8] = [
            0xBA, 0x78, 0x16, 0xBF, 0x8F, 0x01, 0xCF, 0xEA, 0x41, 0x41, 0x40, 0xDE, 0x5D, 0xAE, 0x22, 0x23,
            0xB0, 0x03, 0x61, 0xA3, 0x96, 0x17, 0x7A, 0x9C, 0xB4, 0x10, 0xFF, 0x61, 0xF2, 0x00, 0x15, 0xAD,
        ]

        #expect(RegistryDigest.sha256(of: Array("abc".utf8))?.bytes == expected)
        #expect(RegistryDigest.sha256(of: [])?.bytes.count == RegistryDigest.byteCount)
        #expect(RegistryDigest.sha256(of: Array("abd".utf8)) != RegistryDigest.sha256(of: Array("abc".utf8)))
    }
}
