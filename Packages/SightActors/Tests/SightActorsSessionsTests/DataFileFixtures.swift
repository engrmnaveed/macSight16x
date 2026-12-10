// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

// Fixtures for signed data files. Every name, team, identifier and host here is made up (hard rule 8). No key is
// kept: each test makes its key pairs fresh, in memory, and never writes one anywhere (hard rule 7).

/// An Ed25519 key pair made for one test and thrown away with it.
struct ThrowawayKey {
    let privateKey = Curve25519.Signing.PrivateKey()

    /// The public half, as a key slot holds it: 32 bytes.
    var publicBytes: [UInt8] {
        Array(privateKey.publicKey.rawRepresentation)
    }

    /// Keys with this one in the first slot and nothing in the second.
    var keys: DataFileKeys {
        DataFileKeys(publicBytes, nil)
    }

    /// A signature over exactly these bytes.
    func sign(message: [UInt8]) -> [UInt8] {
        try! Array(privateKey.signature(for: message))
    }

    /// A signature over a file as a file of this kind, made the way the release job makes one.
    func sign(_ file: [UInt8], as kind: DataFileKind = .agents) -> [UInt8] {
        sign(message: DataFileSignature.message(for: file, as: kind))
    }

    /// A refreshed copy of a file, signed by this key as a file of this kind.
    func refreshed(_ file: [UInt8], as kind: DataFileKind = .agents) -> RefreshedDataFile {
        RefreshedDataFile(bytes: file, signature: sign(file, as: kind))
    }
}

/// Valid schema 1 agent registry files, each with one invented agent, and their parts.
enum AgentsFile {
    /// A valid file of this sequence. The agent's name tells files of one sequence apart.
    static func bytes(sequence: Int, name: String = "Example Agent", team: String = "EXAMPLETM1") -> [UInt8] {
        let entry = #"{"key":"example-agent","name":"\#(name)","vendor":"Example Vendor","kind":"agent","# +
            #""surface":"cli","sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"\#(team)","# +
            #""signingId":"com.example.agent"}],"modelHosts":["api.agent.example"],"defaultScope":"coding-agent"}"#
        return file(sequence: sequence, agents: entry)
    }

    /// A file of this sequence whose list of agents is this text.
    static func file(sequence: Int, agents: String) -> [UInt8] {
        Array((#"{"schema":1,"kind":"agents","sequence":\#(sequence),"updated":"2026-12-10","agents":["# + agents +
                "]}").utf8)
    }

    /// The bundled copy of this file, with its digest as the build would compile it in.
    static func bundled(_ bytes: [UInt8]) -> BundledDataFile {
        BundledDataFile(bytes: bytes, digest: RegistryDigest.sha256(of: bytes)!)
    }

    /// The identity of a file: its sequence and the digest of its bytes.
    static func identity(_ bytes: [UInt8], sequence: Int) -> RegistryIdentity {
        RegistryIdentity(sequence: sequence, digest: RegistryDigest.sha256(of: bytes)!)
    }

    /// A process that the one invented agent's signature rule matches.
    static let agentProcess = ObservedProcess(
        key: ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000),
        source: .sampling,
        parent: .known(ProcessKey(pid: 1, startMicroseconds: 1_795_000_000_000_000)),
        ownerUserID: .known(501),
        executablePath: .known(ObservedString("/opt/example/bin/example-agent")),
        name: .known(ObservedString("example-agent")),
        signing: .known(SigningIdentity(
            signingIdentifier: ObservedString("com.example.agent"),
            teamIdentifier: ObservedString("EXAMPLETM1"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        )),
        workingDirectory: .known(ObservedString("/opt/example/work")),
        responsible: .unknown(.notCovered),
        firstSeen: Date(timeIntervalSince1970: 1_796_000_000),
        lastSeen: Date(timeIntervalSince1970: 1_796_000_000),
        exit: nil
    )
}

/// A second kind of data file, invented for tests, so that what holds for one kind can be shown not to reach
/// another. Its text is `example ` and its sequence in digits, such as `example 3`, and nothing else.
struct ExampleFile: SignedDataFile, Equatable {
    enum Refusal: Error, Hashable, CaseIterable, PubliclyLoggable {
        case malformed
    }

    static let kind = DataFileKind("example")
    static let byteLimit = 64

    let sequence: Int

    static func read(_ bytes: [UInt8]) throws(Refusal) -> ExampleFile {
        let prefix = Array("example ".utf8)
        let digits = bytes.dropFirst(prefix.count)
        guard bytes.starts(with: prefix), (1 ... 9).contains(digits.count),
              digits.allSatisfy({ (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) })
        else { throw .malformed }
        let sequence = digits.reduce(0) { $0 * 10 + Int($1 - UInt8(ascii: "0")) }
        guard sequence >= 1 else { throw .malformed }
        return ExampleFile(sequence: sequence)
    }

    static func bytes(sequence: Int) -> [UInt8] {
        Array("example \(sequence)".utf8)
    }

    static func bundled(sequence: Int) -> BundledDataFile {
        let bytes = bytes(sequence: sequence)
        return BundledDataFile(bytes: bytes, digest: RegistryDigest.sha256(of: bytes)!)
    }
}

/// A small seeded random number generator (SplitMix64), so that any failing case can be made again from its seed.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }
}

/// The chooser with these inputs, for agent registry files.
func chooseAgents(
    bundled: BundledDataFile,
    refreshed: RefreshedDataFile? = nil,
    accepted: AcceptedDataFiles = AcceptedDataFiles(),
    keys: DataFileKeys
) -> DataFileChoice<AgentRegistry> {
    DataFileChooser.choose(AgentRegistry.self, bundled: bundled, refreshed: refreshed, accepted: accepted, keys: keys)
}
