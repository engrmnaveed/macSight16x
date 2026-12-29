// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightSampling
import SightSamplingLive

/// The agents of the lab: a registry file made for it, read by the reader of the app's own, and the signatures it
/// names.
///
/// Every agent Sight knows today is known by its signature, one that leads to Apple. The lab cannot sign a program so,
/// and its stand-ins are signed ad hoc. So their signatures are checked as every other program's is, in the time that
/// takes, and what the check found is then replaced by what the registry names. Teams and identifiers are made up.
enum LabAgents {
    /// The registry file.
    static let file = """
    {
      "schema": 1, "kind": "agents", "sequence": 1, "updated": "2026-12-30",
      "agents": [\(entry("lab-agent-one", "Lab agent one")), \(entry("lab-agent-two", "Lab agent two"))]
    }
    """

    private static let team = "EXAMPLETM1"

    private static func entry(_ key: String, _ name: String) -> String {
        """
        {
          "key": "\(key)", "name": "\(name)", "vendor": "Traffic lab", "kind": "agent", "surface": "cli",
          "sessionRoot": true, "modelHosts": [], "defaultScope": "coding-agent",
          "match": [{ "kind": "codeSignature", "teamId": "\(team)", "signingId": "com.example.\(key)" }]
        }
        """
    }

    /// What recognizes them. The digest stands for no file: only an identity to tell registries apart is made of it.
    static func matcher() throws -> AgentMatcher {
        let digest = RegistryDigest(bytes: [UInt8](repeating: 1, count: RegistryDigest.byteCount))
        guard let digest else { throw LabFailure.notMade("the registry's digest") }
        return try AgentMatcher(AgentRegistry(decoding: Array(file.utf8)), digest: digest)
    }

    /// The agent a stand-in is known as, by the registry's key.
    static func key(of name: StandInName) -> AgentKey? {
        switch name {
        case .agentOne, .agentTwo: AgentKey(rawValue: name.rawValue)
        case .worker, .browser: nil
        }
    }

    /// The signature the registry knows a stand-in by.
    static func signature(of name: StandInName) -> SigningIdentity? {
        key(of: name).map { key in
            SigningIdentity(
                signingIdentifier: ObservedString("com.example." + key.rawValue),
                teamIdentifier: ObservedString(team),
                isPlatformBinary: false,
                isAdHoc: false,
                validity: .anchoredToApple
            )
        }
    }
}

/// Reads who signed a program as the app does, and says of the stand-ins of the lab's agents what the registry says.
struct LabSigningReader: SigningReader {
    private let live = LiveSigningReader()
    /// The signatures by the path of the stand-in's program.
    private let made: [ObservedString: SigningIdentity]

    /// Makes the reader for the stand-ins in a folder.
    init(_ folder: LabFolder) {
        made = Dictionary(uniqueKeysWithValues: StandInName.allCases.compactMap { name in
            LabAgents.signature(of: name).map { (ObservedString(folder.path(of: name)), $0) }
        })
    }

    func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure> {
        live.readSigning(of: process).map { reading in
            made[reading.path].map { SignatureReading(identity: $0, path: reading.path) } ?? reading
        }
    }
}
