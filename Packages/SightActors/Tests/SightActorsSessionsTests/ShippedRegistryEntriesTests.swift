// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
import SightActorsSessions
import SightCore
import Testing

/// The entries of the registry file bundled with the app, held to what review asks of every entry
/// (actors-and-agents §3): each is recognized by its own signature, checked against the anchor, and by nothing
/// weaker; no two entries claim one program; and no entry starts wider than its kind needs.
///
/// The facts are built from the file itself, so an entry added later is held to the same tests. A negative case
/// changes one thing: the team or the identifier, to a reserved example value (`EXAMPLETM1`, `com.example.*`) or to
/// another entry's, or how far the signature was checked.
@Suite("The entries of the registry file bundled with the app")
struct ShippedRegistryEntriesTests {
    /// One signature rule of the shipped file, and the entry it belongs to.
    struct Signature: CustomStringConvertible {
        let entry: RegistryEntry
        let team: String
        let signingIdentifier: String

        var description: String {
            "\(entry.key.rawValue): \(team) \(signingIdentifier)"
        }
    }

    /// Teams and signing identifiers from the reserved example values, which no real program has.
    static let exampleTeams = ["EXAMPLETM1", "EXAMPLETM9"]
    static let exampleIdentifiers = ["com.example.agent", "example-agent"]

    /// The shipped file's matcher, chosen as the app chooses it: the bundled copy against its compiled digest.
    static func shipped() throws -> AgentMatcher {
        let choice = try DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: Repository.bytes(ShippedRegistryTests.path),
            compiledDigest: CompiledDigests.agents,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )
        try #require(choice.outcome == .bundled)
        return choice.matcher
    }

    /// Every signature rule of the registry, in the order of the file.
    static func signatures(in registry: AgentRegistry) -> [Signature] {
        registry.entries.flatMap { entry in
            entry.rules.compactMap { rule in
                guard case let .codeSignature(team, identifier) = rule else { return nil }
                return Signature(entry: entry, team: team.untrusted, signingIdentifier: identifier.untrusted)
            }
        }
    }

    /// Whether an entry has a signature rule for exactly this team and identifier, compared byte for byte.
    static func claims(_ entry: RegistryEntry, team: String, signingIdentifier: String) -> Bool {
        entry.rules.contains { rule in
            guard case let .codeSignature(ruleTeam, ruleIdentifier) = rule else { return false }
            return ruleTeam.untrusted.utf8.elementsEqual(team.utf8)
                && ruleIdentifier.untrusted.utf8.elementsEqual(signingIdentifier.utf8)
        }
    }

    /// The entry with a rule for exactly this pair, if there is one: the only entry a fact with this pair may match.
    static func owner(in registry: AgentRegistry, team: String, signingIdentifier: String) -> RegistryEntry? {
        registry.entries.first { claims($0, team: team, signingIdentifier: signingIdentifier) }
    }

    /// A process as a provider reports it: a program at an invented path, with this signature. By default the
    /// signature names a team, is not ad hoc, is no part of macOS and passed `anchor apple generic`.
    static func process(
        team: String?,
        signingIdentifier: String,
        validity: SignatureValidity = .anchoredToApple,
        adHoc: Bool = false,
        platform: Bool = false
    ) -> ObservedProcess {
        var process = AgentsFile.agentProcess
        process.signing = .known(SigningIdentity(
            signingIdentifier: ObservedString(signingIdentifier),
            teamIdentifier: team.map(ObservedString.init),
            isPlatformBinary: platform,
            isAdHoc: adHoc,
            validity: validity
        ))
        return process
    }

    @Test func `the file lists entries, and every rule is a signature rule: none says where a program is`() throws {
        let registry = try Self.shipped().registry

        #expect(!registry.entries.isEmpty)
        for entry in registry.entries {
            #expect(entry.rules.allSatisfy { $0.kind == .codeSignature }, "\(entry.key.rawValue)")
        }
    }

    @Test func `a rule's own signature, checked against the anchor, is its entry's, wherever the program is`() throws {
        let matcher = try Self.shipped()
        let signatures = Self.signatures(in: matcher.registry)

        #expect(signatures.count == matcher.registry.entries.map(\.rules.count).reduce(0, +))
        for signature in signatures {
            var process = Self.process(team: signature.team, signingIdentifier: signature.signingIdentifier)
            let found = matcher.recognize(process)
            #expect(found?.entry == signature.entry, "\(signature)")
            #expect(found?.rule == .codeSignature, "\(signature)")

            // Only an entry that starts sessions starts one, and then by its signature.
            let root = matcher.sessionRoot(process)
            if signature.entry.isSessionRoot {
                #expect(root == AgentMatch(agent: signature.entry.key, rule: .codeSignature), "\(signature)")
            } else {
                #expect(root == nil, "\(signature)")
            }

            // The path plays no part: with none reported, the answer is the same.
            process.executablePath = .unknown(.notReported)
            #expect(matcher.recognize(process) == found, "\(signature)")
        }
    }

    @Test func `an entry's signing identifier under another team is not that entry`() throws {
        let matcher = try Self.shipped()
        let signatures = Self.signatures(in: matcher.registry)
        let teams = Self.exampleTeams + signatures.map(\.team)

        for signature in signatures {
            for team in teams where !team.utf8.elementsEqual(signature.team.utf8) {
                let process = Self.process(team: team, signingIdentifier: signature.signingIdentifier)
                let owner = Self.owner(in: matcher.registry, team: team, signingIdentifier: signature.signingIdentifier)
                #expect(matcher.recognize(process)?.entry == owner, "\(signature) under \(team)")
            }
            for team in Self.exampleTeams {
                let process = Self.process(team: team, signingIdentifier: signature.signingIdentifier)
                #expect(matcher.recognize(process) == nil, "\(signature) under \(team)")
            }
        }
    }

    @Test func `an entry's team with another signing identifier is not that entry`() throws {
        let matcher = try Self.shipped()
        let signatures = Self.signatures(in: matcher.registry)
        let identifiers = Self.exampleIdentifiers + signatures.map(\.signingIdentifier)

        for signature in signatures {
            for identifier in identifiers where !identifier.utf8.elementsEqual(signature.signingIdentifier.utf8) {
                let process = Self.process(team: signature.team, signingIdentifier: identifier)
                let owner = Self.owner(in: matcher.registry, team: signature.team, signingIdentifier: identifier)
                #expect(matcher.recognize(process)?.entry == owner, "\(signature) as \(identifier)")
            }
            for identifier in Self.exampleIdentifiers {
                let process = Self.process(team: signature.team, signingIdentifier: identifier)
                #expect(matcher.recognize(process) == nil, "\(signature) as \(identifier)")
            }
        }
    }

    @Test func `a signature not checked against the anchor, ad hoc, of macOS or naming no team is no entry's`() throws {
        let matcher = try Self.shipped()

        for signature in Self.signatures(in: matcher.registry) {
            let team = signature.team
            let identifier = signature.signingIdentifier
            var weaker = [
                Self.process(team: team, signingIdentifier: identifier, validity: .notChecked),
                Self.process(team: team, signingIdentifier: identifier, validity: .invalid),
                Self.process(team: team, signingIdentifier: identifier, validity: .validWithoutAppleAnchor),
                Self.process(team: team, signingIdentifier: identifier, adHoc: true),
                Self.process(team: team, signingIdentifier: identifier, platform: true),
                Self.process(team: nil, signingIdentifier: identifier),
                Self.process(team: "", signingIdentifier: identifier),
            ]
            var unread = Self.process(team: team, signingIdentifier: identifier)
            unread.signing = .unknown(.notReported)
            weaker.append(unread)

            for process in weaker {
                #expect(matcher.recognize(process) == nil, "\(signature)")
                #expect(matcher.sessionRoot(process) == nil, "\(signature)")
            }
        }
    }

    /// OpenAI's team signs a `node` that its desktop app ships (M2-03). A signature names no file, so a rule for that
    /// pair would recognize every script that `node` runs (actors-and-agents §3, review rules).
    @Test func `a vendor's own signed interpreter is no entry's`() throws {
        let matcher = try Self.shipped()
        let interpreter = Self.process(team: "2DC432GLL2", signingIdentifier: "node")

        #expect(matcher.recognize(interpreter) == nil)
        #expect(matcher.sessionRoot(interpreter) == nil)
        #expect(Self.owner(in: matcher.registry, team: "2DC432GLL2", signingIdentifier: "node") == nil)
    }

    /// A program with no identifier of its own is signed with its file name, so an identifier that is a shell's, an
    /// interpreter's or a launcher's name, whole or after its last dot, is most likely one of those programs.
    @Test func `no signing identifier is the name of a shell, an interpreter or a launcher`() throws {
        let registry = try Self.shipped().registry

        for signature in Self.signatures(in: registry) {
            let identifier = signature.signingIdentifier
            let lastPart = identifier.split(separator: ".").last.map(String.init) ?? identifier
            #expect(!RegistryText.isInterpreter(identifier), "\(signature)")
            #expect(!RegistryText.isInterpreter(lastPart), "\(signature)")
        }
    }

    @Test func `no two entries claim one signature, so no fact is two entries'`() throws {
        let registry = try Self.shipped().registry

        for signature in Self.signatures(in: registry) {
            let claimants = registry.entries.filter {
                Self.claims($0, team: signature.team, signingIdentifier: signature.signingIdentifier)
            }
            #expect(claimants.map(\.key) == [signature.entry.key], "\(signature)")
        }
    }

    /// Schema 1 requires a default scope on every entry, but the field is not applied to an app: an app has no scope
    /// unless the person gives it one (policy-engine §2). So an app's entry carries the narrowest preset, which is
    /// only where a scope the person gives it would start, and it starts no session.
    @Test func `every app starts no session and carries the narrowest preset, Model only`() throws {
        let apps = try Self.shipped().registry.entries.filter { $0.kind == .app }

        #expect(!apps.isEmpty)
        for app in apps {
            #expect(!app.isSessionRoot, "\(app.key.rawValue)")
            #expect(app.defaultScope == .modelOnly, "\(app.key.rawValue)")
        }
    }

    /// The schema lets a file give no scope wider than Coding agent (`Trusted` and `Custom` are refused). Within
    /// that, an agent gets Coding agent at most, and a bot Assistant bot at most.
    @Test func `every default scope is one a file may give, and no wider than the entry's kind needs`() throws {
        let registry = try Self.shipped().registry

        for entry in registry.entries {
            let name = entry.key.rawValue
            #expect(RegistryEntry.ScopePreset.allCases.contains(entry.defaultScope), "\(name)")
            switch entry.kind {
            case .app:
                #expect(entry.defaultScope == .modelOnly, "\(name)")
            case .agent:
                #expect([.codingAgent, .modelOnly].contains(entry.defaultScope), "\(name)")
            case .bot:
                #expect([.assistantBot, .modelOnly].contains(entry.defaultScope), "\(name)")
            }
        }
    }

    /// The reader refuses two names that are one under canonical equivalence. A person also reads two names that
    /// differ only in letter case or spacing as one, so the shipped file keeps those apart too.
    @Test func `no two names read as one to a person, letter case and spaces aside`() throws {
        let registry = try Self.shipped().registry
        let folded = registry.entries.map { $0.name.untrusted.lowercased().filter { !$0.isWhitespace } }

        #expect(Set(folded).count == folded.count)
    }
}
