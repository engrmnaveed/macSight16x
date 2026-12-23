// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// When the reader says that a program is part of macOS: its signature carries the platform flag, which whoever signs a
/// file writes, and satisfies `anchor apple`, which only Apple's own software does. Every signature and every answer of
/// the system here is made up, and no process is read.
struct PlatformFlagTests {
    /// A signature as the system reads it, before anything is asked of its flag.
    static func signature(
        flag: Bool,
        team: String? = nil,
        adHoc: Bool = false,
        _ validity: AppleAnchorCheck.Validity
    ) -> AppleAnchorCheck.Signature {
        AppleAnchorCheck.Signature(
            identifier: "com.example.tool",
            teamIdentifier: team,
            isPlatformBinary: flag,
            isAdHoc: adHoc,
            validity: validity
        )
    }

    /// One program: its signature, what the system answers when asked whether it is Apple's own (`nil` if it must not
    /// be asked), and what the reader says.
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let signature: AppleAnchorCheck.Signature
        var applesOwn: OSStatus?
        let isPartOfMacOS: Bool

        var testDescription: String {
            name
        }
    }

    static let rows = [
        Row(
            name: "the flag with Apple's own signature",
            signature: signature(flag: true, .anchoredToApple), applesOwn: errSecSuccess, isPartOfMacOS: true
        ),
        Row(
            name: "the flag with a Developer ID signature",
            signature: signature(flag: true, team: "EXAMPLETM1", .anchoredToApple), applesOwn: errSecCSReqFailed,
            isPartOfMacOS: false
        ),
        Row(
            name: "the flag with a certificate Apple issued that names no team",
            signature: signature(flag: true, .anchoredToApple), applesOwn: errSecCSReqFailed, isPartOfMacOS: false
        ),
        Row(
            name: "the flag on an ad hoc signature",
            signature: signature(flag: true, adHoc: true, .validWithoutAppleAnchor), isPartOfMacOS: false
        ),
        Row(
            name: "the flag on a signature that is not valid",
            signature: signature(flag: true, .invalid), isPartOfMacOS: false
        ),
        Row(
            name: "no flag, a Developer ID signature",
            signature: signature(flag: false, team: "EXAMPLETM1", .anchoredToApple), isPartOfMacOS: false
        ),
        Row(
            name: "no flag, a signature with no team",
            signature: signature(flag: false, .anchoredToApple), isPartOfMacOS: false
        ),
    ]

    /// Every real program with the flag satisfies both requirements, so only made-up answers show which one the flag
    /// rests on.
    @Test(arguments: rows)
    func `a program is part of macOS only with the flag on a signature of Apple's own`(_ row: Row) throws {
        var asked: [AppleAnchorCheck.Requirement] = []
        let checked = AppleAnchorCheck.signature(
            asking: { requirement in
                asked.append(requirement)
                switch requirement {
                case .appleIssued: return .success(row.signature.validity)
                case .applesOwn: return AppleAnchorCheck.validity(status: row.applesOwn ?? errSecSuccess)
                }
            },
            reading: { validity in
                var read = row.signature
                read.validity = validity
                return .success(read)
            }
        )
        #expect(asked == (row.applesOwn == nil ? [.appleIssued] : [.appleIssued, .applesOwn]), "each asked once")
        var expected = row.signature
        expected.isPlatformBinary = row.isPartOfMacOS
        #expect(checked == .success(expected), "nothing but the flag changes")
        #expect(try Self.identity(checked).isPartOfMacOS == row.isPartOfMacOS)
    }

    /// An agent the registry knows by its signature, or by its path, cannot hide from it by setting the flag.
    @Test(arguments: rows)
    func `whatever says it is part of macOS and is not starts its session like any agent`(_ row: Row) throws {
        let checked = AppleAnchorCheck.confirmingFlag(of: row.signature) {
            AppleAnchorCheck.validity(status: row.applesOwn ?? errSecSuccess)
        }
        let agent = try Self.process(signing: Self.identity(checked))
        let matcher = try Self.matcher()
        let isKnownBySignature = row.signature.validity == .anchoredToApple && row.signature.teamIdentifier != nil
        let rule: MatchRule? = row.isPartOfMacOS ? nil : isKnownBySignature ? .codeSignature : .executablePath
        #expect(matcher.sessionRoot(agent)?.rule == rule)

        var memory = AttributionMemory(began: .distantPast)
        let answer = LineageResolver(recognizer: matcher).resolve(agent.key, in: OneProcess(agent), memory: &memory)
        #expect(answer.session?.process == (row.isPartOfMacOS ? nil : agent.key))
        #expect((answer.actor == .system) == row.isPartOfMacOS)
    }

    // MARK: Made-up records

    /// A table that holds one process.
    struct OneProcess: ProcessTable {
        let only: ObservedProcess

        init(_ only: ObservedProcess) {
            self.only = only
        }

        func process(_ key: ProcessKey) -> ObservedProcess? {
            key == only.key ? only : nil
        }
    }

    /// The signature as the reader hands it on.
    static func identity(
        _ checked: Result<AppleAnchorCheck.Signature, AppleAnchorCheck.Failure>
    ) throws -> SigningIdentity {
        let facts = try LiveSignatureCalls.facts(checked).get()
        return try SigningIdentity(
            signingIdentifier: ObservedString(#require(facts.identifier)),
            teamIdentifier: facts.teamIdentifier.map(ObservedString.init),
            isPlatformBinary: facts.isPlatformBinary,
            isAdHoc: facts.isAdHoc,
            validity: facts.validity
        )
    }

    /// A process `launchd` started, whose program is at a path the registry names.
    static func process(signing: SigningIdentity) -> ObservedProcess {
        let started = Date(timeIntervalSince1970: 1_796_000_000)
        let key = ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000)
        return ObservedProcess(
            key: key,
            source: .sampling,
            parent: .known(ProcessKey(pid: 1, startMicroseconds: 1_795_000_000_000_000)),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString("/opt/example/bin/example-agent")),
            name: .unknown(.notReported),
            signing: .known(signing),
            workingDirectory: .unknown(.notReported),
            responsible: .known(key),
            firstSeen: started,
            lastSeen: started,
            exit: nil
        )
    }

    /// A made-up registry that knows one agent by its signature and by its path.
    static func matcher() throws -> AgentMatcher {
        let file = """
        {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[{"key":"example-agent",\
        "name":"Example Agent","vendor":"Example Vendor","kind":"agent","surface":"cli","sessionRoot":true,"match":[\
        {"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.tool"},\
        {"kind":"executablePath","directory":"/opt/example/bin","name":"example-agent"}],\
        "modelHosts":["api.agent.example"],"defaultScope":"coding-agent"}]}
        """
        let digest = try #require(RegistryDigest(bytes: [UInt8](repeating: 1, count: 32)))
        return try AgentMatcher(AgentRegistry(decoding: Array(file.utf8)), digest: digest)
    }

    @Test func `a signature that fails between the two checks is not valid, and not part of macOS`() {
        let checked = AppleAnchorCheck.confirmingFlag(of: Self.signature(flag: true, .anchoredToApple)) {
            AppleAnchorCheck.validity(status: errSecCSGuestInvalid)
        }
        #expect(checked == .success(Self.signature(flag: false, .invalid)))
    }

    @Test func `when the second check does not run to an answer, the signature is not known`() {
        for status in [errSecCSStaticCodeChanged, errSecCSInternalError, errSecCSNoSuchCode] {
            let checked = AppleAnchorCheck.confirmingFlag(of: Self.signature(flag: true, .anchoredToApple)) {
                AppleAnchorCheck.validity(status: status)
            }
            #expect(checked == .failure(AppleAnchorCheck.failure(status)))
        }
    }
}
