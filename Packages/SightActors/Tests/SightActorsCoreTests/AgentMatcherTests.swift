// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A registry of made-up entries, one for each thing the matcher must tell apart.
enum MatcherFixture {
    static let agentPath = "/opt/example/bin/example-agent"
    static let pathAgentPath = "/opt/example/tools/example-path-agent"

    static let file = File.file(agents: [
        // Recognized by its signature, and by its path.
        File.entry(match: [File.signature(), File.path()]),
        // Recognized by its path alone.
        File.entry(
            key: "example-path-agent",
            name: "Example Path Agent",
            match: [File.path(directory: "/opt/example/tools", name: "example-path-agent")]
        ),
        // An app: named by its signature, never a session.
        File.entry(
            key: "example-runtime",
            name: "Example Runtime",
            kind: "app",
            surface: "desktop",
            sessionRoot: false,
            match: [File.signature(team: "EXAMPLETM2", id: "com.example.runtime")],
            modelHosts: [],
            defaultScope: "model-only"
        ),
        // A helper of the agent's that starts no session of its own.
        File.entry(key: "example-helper", sessionRoot: false, match: [File.signature(id: "com.example.agent.helper")]),
        // Identifiers with a K, which the Kelvin sign imitates.
        File.entry(
            key: "kit-agent",
            match: [
                File.signature(team: "EXAMPLETK1", id: "com.example.Kit"),
                File.path(directory: "/opt/example/bin", name: "Kit"),
            ]
        ),
    ])

    static let matcher = try! File.matcher(file)

    /// The key and kind of rule the matcher finds, or `nil`.
    static func found(_ process: ObservedProcess) -> (String, MatchRule)? {
        matcher.recognize(process).map { ($0.entry.key.rawValue, $0.rule) }
    }

    static func found(_ path: String, _ signing: Observed<SigningIdentity>) -> (String, MatchRule)? {
        found(Record.at(path, signing))
    }
}

typealias Matched = MatcherFixture

@Suite("Matching a process against the registry")
struct AgentMatcherTests {
    @Test func `the agent's own signature matches by signature, wherever the program is`() {
        let found = Matched.found("/opt/example/moved/anything", Record.signing())

        #expect(found?.0 == "example-agent")
        #expect(found?.1 == .codeSignature)
    }

    @Test func `signature rules come before path rules, so a weaker kind never outranks a stronger one`() {
        // The runtime's signature, at the agent's path: the signature wins.
        let found = Matched.found(Matched.agentPath, Record.signing(team: "EXAMPLETM2", id: "com.example.runtime"))

        #expect(found?.0 == "example-runtime")
        #expect(found?.1 == .codeSignature)
    }

    @Test func `the agent's path matches by path when the signature says nothing trustworthy`() {
        #expect(Matched.found(Matched.agentPath, .unknown(.notReported))?.1 == .executablePath)
        #expect(Matched.found(Matched.pathAgentPath, .unknown(.notReported))?.0 == "example-path-agent")
    }

    @Test func `an entry of any kind is named, and only a session root starts a session`() {
        let app = Record.at("/opt/example/other/runtime", Record.signing(team: "EXAMPLETM2", id: "com.example.runtime"))
        let helper = Record.at("/opt/example/other/helper", Record.signing(id: "com.example.agent.helper"))
        let agent = Record.at("/opt/example/other/agent", Record.signing())

        #expect(Matched.matcher.recognize(app)?.entry.kind == .app)
        #expect(Matched.matcher.sessionRoot(app) == nil)
        #expect(Matched.matcher.recognize(helper)?.entry.key.rawValue == "example-helper")
        #expect(Matched.matcher.sessionRoot(helper) == nil)
        #expect(
            Matched.matcher.sessionRoot(agent)
                == AgentMatch(agent: AgentKey(rawValue: "example-agent"), rule: .codeSignature)
        )
    }

    @Test func `a process that runs nothing the registry knows matches nothing`() {
        #expect(Matched
            .found("/opt/example/bin/other", Record.signing(team: "EXAMPLETM3", id: "com.example.other")) == nil)
        #expect(Matched.found(Record.process(path: .unknown(.notReported))) == nil)
    }

    @Test func `the matcher carries the identity of its file`() throws {
        let registry = try File.read(File.file(sequence: 9))
        let first = AgentMatcher(registry, digest: File.digest(1))
        let same = AgentMatcher(registry, digest: File.digest(1))
        let other = AgentMatcher(registry, digest: File.digest(2))

        #expect(first.identity == RegistryIdentity(sequence: 9, digest: File.digest(1)))
        #expect(first.identity == same.identity)
        #expect(first.identity != other.identity)
        #expect(RegistryDigest(bytes: [UInt8](repeating: 0, count: 31)) == nil)
        #expect(RegistryDigest(bytes: [UInt8](repeating: 0, count: 33)) == nil)
    }

    @Test func `the empty matcher recognizes nothing, and its identity is no file's`() throws {
        let empty = AgentMatcher.empty
        let records = [
            Record.at("/opt/example/moved/anything", Record.signing()),
            Record.at(Matched.agentPath),
            Record.at(Matched.pathAgentPath),
            Record.at("/opt/example/other/runtime", Record.signing(team: "EXAMPLETM2", id: "com.example.runtime")),
        ]
        // A file with no entries, of the lowest sequence a file may have, and the empty matcher's own digest.
        let zeroes = try #require(RegistryDigest(bytes: [UInt8](repeating: 0, count: RegistryDigest.byteCount)))
        let emptyFile = try AgentMatcher(File.read(File.file(agents: [])), digest: zeroes)

        #expect(records.allSatisfy { Matched.matcher.recognize($0) != nil })
        #expect(records.allSatisfy { empty.recognize($0) == nil && empty.sessionRoot($0) == nil })
        #expect(empty.registry.entries.isEmpty)
        #expect(empty.identity.sequence == 0)
        #expect(empty.identity.digest.bytes == [UInt8](repeating: 0, count: RegistryDigest.byteCount))
        #expect([empty.registry.updated.year, empty.registry.updated.month, empty.registry.updated.day] == [1970, 1, 1])
        #expect(empty.identity != emptyFile.identity)
        #expect(File.refusal(File.file(sequence: 0, agents: [])) == .badSequence)
    }
}

/// Threat case 33: an ad hoc or unsigned program carrying an agent's name.
@Suite("A program that claims an agent's name")
struct ClaimedNameTests {
    @Test func `the name is never read: a program named like the agent elsewhere matches nothing`() {
        let process = Record.process(path: .known(ObservedString("/opt/example/other/x")), name: "example-agent")

        #expect(Matched.found(process) == nil)
    }

    @Test(arguments: [
        (
            "ad hoc, claiming the agent's identifier",
            Record.signing(team: nil, validity: .validWithoutAppleAnchor, adHoc: true)
        ),
        ("ad hoc, claiming the agent's team too", Record.signing(validity: .validWithoutAppleAnchor, adHoc: true)),
        ("unsigned", Record.signing(team: nil, validity: .invalid)),
        ("signing not read", .unknown(.notReported)),
    ] as [(String, Observed<SigningIdentity>)])
    func `an ad hoc or unsigned program carrying the agent's identifiers matches nothing elsewhere`(
        _ name: String,
        signing: Observed<SigningIdentity>
    ) {
        #expect(Matched.found("/opt/example/other/example-agent", signing) == nil, "\(name)")
    }

    @Test(arguments: [
        ("ad hoc", Record.signing(team: nil, validity: .validWithoutAppleAnchor, adHoc: true)),
        ("unsigned", Record.signing(team: nil, validity: .invalid)),
        ("signing not read", .unknown(.notReported)),
        ("self-signed, claiming the agent's team and identifier", Record.signing(validity: .validWithoutAppleAnchor)),
        ("claiming another team, not anchored", Record.signing(team: "EXAMPLETM7", validity: .validWithoutAppleAnchor)),
        ("signed by the agent's team, another identifier", Record.signing(id: "com.example.agent.other")),
    ] as [(String, Observed<SigningIdentity>)])
    func `at the path rule's location it matches by path only, never by signature`(
        _ name: String,
        signing: Observed<SigningIdentity>
    ) {
        let found = Matched.found(Matched.agentPath, signing)

        #expect(found?.0 == "example-agent", "\(name)")
        #expect(found?.1 == .executablePath, "\(name)")
    }

    @Test func `at the path rule's location, a program validly signed by another team matches nothing`() {
        #expect(Matched.found(Matched.agentPath, Record.signing(team: "EXAMPLETM7", id: "com.example.other")) == nil)
        #expect(Matched.found(Matched.agentPath, Record.signing(team: "EXAMPLETM7")) == nil)
    }

    @Test func `another team's team identifier that is cut or not ASCII is still another team`() {
        let cut = Observed.known(SigningIdentity(
            signingIdentifier: ObservedString("com.example.agent"),
            teamIdentifier: Record.truncated("EXAMPLETM1"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))

        #expect(Matched.found(Matched.agentPath, cut) == nil)
        #expect(Matched.found(Matched.agentPath, Record.signing(team: "EXAMPLET\u{041C}1")) == nil)
    }

    @Test func `an entry with only a path rule matches by path whoever signed the program`() {
        let found = Matched.found(Matched.pathAgentPath, Record.signing(team: "EXAMPLETM7", id: "com.example.other"))

        #expect(found?.0 == "example-path-agent")
        #expect(found?.1 == .executablePath)
    }
}

/// Threat case 34: the agent's program re-signed, stripped, or reported invalid or not anchored to Apple.
@Suite("The agent's program with its signature changed")
struct ChangedSignatureTests {
    static let changed: [(String, Observed<SigningIdentity>)] = [
        ("re-signed ad hoc", Record.signing(validity: .validWithoutAppleAnchor, adHoc: true)),
        ("re-signed ad hoc and reported anchored", Record.signing(adHoc: true)),
        ("signature stripped", .unknown(.notReported)),
        ("signature stripped, and read so", .known(.ofNobody)),
        ("reported invalid", Record.signing(validity: .invalid)),
        ("not checked", Record.signing(validity: .notChecked)),
        ("valid but not anchored to Apple", Record.signing(validity: .validWithoutAppleAnchor)),
        ("anchored, but naming no team", Record.signing(team: nil)),
        ("anchored, with an empty team", Record.signing(team: "")),
    ]

    @Test(arguments: changed)
    func `the matcher gives no signature match`(_ name: String, signing: Observed<SigningIdentity>) {
        #expect(Matched.found("/opt/example/moved/example-agent", signing) == nil, "\(name)")
        #expect(Matched.found(Matched.agentPath, signing)?.1 != .codeSignature, "\(name)")
    }

    @Test(arguments: changed)
    func `the resolver with the matcher starts no session by signature`(
        _ name: String,
        signing: Observed<SigningIdentity>
    ) {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let program = Program(path: .known(ObservedString("/opt/example/moved/example-agent")), signing: signing)
        let agent = tree.add(700, at: 20, parent: shell, program)
        var memory = AttributionMemory()

        let result = LineageResolver(recognizer: Matched.matcher).resolve(agent, in: tree.snapshot, memory: &memory)

        #expect(result.session == nil, "\(name)")
    }
}

/// Threat case 38: an entry aimed at a part of macOS.
@Suite("A part of macOS")
struct PlatformProgramTests {
    @Test func `a part of macOS with an entry's exact team and identifier matches nothing`() {
        #expect(Matched.found("/opt/example/moved/x", Record.signing(platform: true)) == nil)
    }

    /// A provider gives the platform flag only for Apple's own software (`SigningIdentity.isPlatformBinary`), so an
    /// agent signed with a Developer ID that sets it is given without it, and is known by its signature as ever.
    @Test func `an agent signed with a Developer ID is matched by its team and identifier, whatever flag it sets`() {
        let found = Matched.found("/opt/example/moved/x", Record.signing(platform: false))
        #expect(found?.0 == "example-agent")
        #expect(found?.1 == .codeSignature)
    }

    @Test func `a platform program at a path rule's location matches nothing`() {
        #expect(Matched.found(Matched.agentPath, Record.signing(team: nil, id: "com.example.x", platform: true)) == nil)
        #expect(Matched.found(Matched.pathAgentPath, Record.signing(team: nil, platform: true)) == nil)
    }

    /// Signatures that say the program is part of macOS and were not shown to lead to Apple. Whoever signs a file
    /// writes that flag.
    static let claims: [(String, Observed<SigningIdentity>)] = [
        ("ad hoc", Record.signing(team: nil, validity: .validWithoutAppleAnchor, adHoc: true, platform: true)),
        ("valid but not anchored to Apple", Record.signing(validity: .validWithoutAppleAnchor, platform: true)),
        ("invalid", Record.signing(validity: .invalid, platform: true)),
        ("not checked", Record.signing(validity: .notChecked, platform: true)),
    ]

    @Test(arguments: claims)
    func `a program that only says it is part of macOS is matched like any other`(
        _ name: String,
        signing: Observed<SigningIdentity>
    ) {
        for path in [Matched.agentPath, Matched.pathAgentPath] {
            var plain = signing
            if case var .known(identity) = signing {
                identity.isPlatformBinary = false
                plain = .known(identity)
            }
            #expect(Matched.found(path, signing)?.0 == Matched.found(path, plain)?.0, "\(name)")
            #expect(Matched.found(path, signing)?.1 == .executablePath, "\(name)")
        }
        // The signature itself still names nobody.
        #expect(Matched.found("/opt/example/moved/x", signing) == nil, "\(name)")
    }

    @Test(arguments: claims)
    func `an agent known by its path starts its session, whatever its signature says of macOS`(
        _ name: String,
        signing: Observed<SigningIdentity>
    ) {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let program = Program(path: .known(ObservedString(Matched.pathAgentPath)), signing: signing)
        let agent = tree.add(700, at: 20, parent: shell, program)
        let tool = tree.add(701, at: 21, parent: agent, .curl)
        var memory = AttributionMemory()
        let resolver = LineageResolver(recognizer: Matched.matcher)

        #expect(resolver.resolve(tool, in: tree.snapshot, memory: &memory).session?.process == agent, "\(name)")
    }
}

/// Threat case 39: text that looks like an entry's but is not, byte for byte.
@Suite("Look-alike identifiers and paths")
struct LookAlikeTests {
    @Test func `plain Swift comparison would call the Kelvin sign a K, which is why matching is byte for byte`() {
        #expect("EXAMPLET\u{212A}1" == "EXAMPLETK1")
        #expect("com.example.\u{212A}it" == "com.example.Kit")
    }

    @Test(arguments: [
        ("a Kelvin sign in the team", "EXAMPLET\u{212A}1", "com.example.Kit"),
        ("a Kelvin sign in the identifier", "EXAMPLETK1", "com.example.\u{212A}it"),
        ("a Cyrillic letter in the team", "EXAMPLET\u{041A}1", "com.example.Kit"),
        ("a Cyrillic letter in the identifier", "EXAMPLETK1", "com.ex\u{0430}mple.Kit"),
        ("a trailing space", "EXAMPLETK1", "com.example.Kit "),
        ("a leading space", "EXAMPLETK1", " com.example.Kit"),
        ("a trailing NUL", "EXAMPLETK1", "com.example.Kit\u{0}"),
        ("a team with a trailing NUL", "EXAMPLETK1\u{0}", "com.example.Kit"),
        ("a different letter case", "EXAMPLETK1", "com.example.kit"),
        ("a decomposed accent", "EXAMPLETK1", "com.example.Kit\u{301}"),
    ])
    func `a look-alike signature matches nothing`(_ name: String, team: String, id: String) {
        let found = Matched.found("/opt/example/moved/x", Record.signing(team: team, id: id))

        #expect(found == nil, "\(name)")
    }

    @Test(arguments: [
        ("a Kelvin sign", "/opt/example/bin/\u{212A}it"),
        ("a Cyrillic letter", "/opt/ex\u{0430}mple/bin/example-agent"),
        ("a trailing space", "/opt/example/bin/example-agent "),
        ("a trailing NUL", "/opt/example/bin/example-agent\u{0}"),
        ("another letter case", "/opt/Example/bin/example-agent"),
        ("a dot component", "/opt/example/bin/./example-agent"),
        ("a doubled slash", "/opt/example//bin/example-agent"),
        ("a precomposed accent", "/opt/example/bin/\u{E9}xample-agent"),
        ("a decomposed accent", "/opt/example/bin/e\u{301}xample-agent"),
    ])
    func `a look-alike path matches nothing`(_ name: String, path: String) {
        #expect(Matched.found(path, .unknown(.notReported)) == nil, "\(name)")
    }

    @Test func `the plain forms match, so the look-alikes differ only where they look alike`() {
        #expect(Matched.found("/opt/example/moved/x", Record.signing(team: "EXAMPLETK1", id: "com.example.Kit"))?.0
            == "kit-agent")
        #expect(Matched.found("/opt/example/bin/Kit", .unknown(.notReported))?.0 == "kit-agent")
        #expect(Matched.found(Matched.agentPath, .unknown(.notReported))?.0 == "example-agent")
    }

    @Test func `observed text that was cut matches nothing, even when what is left is exact`() {
        let cutPath = Record.process(path: .known(Record.truncated(Matched.agentPath)))
        let cutIdentifier = Observed.known(SigningIdentity(
            signingIdentifier: Record.truncated("com.example.agent"),
            teamIdentifier: ObservedString("EXAMPLETM1"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))
        let cutTeam = Observed.known(SigningIdentity(
            signingIdentifier: ObservedString("com.example.agent"),
            teamIdentifier: Record.truncated("EXAMPLETM1"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))

        #expect(Matched.found(cutPath) == nil)
        #expect(Matched.found("/opt/example/moved/x", cutIdentifier) == nil)
        #expect(Matched.found("/opt/example/moved/x", cutTeam) == nil)
    }

    @Test func `a path far longer than any rule matches nothing and is not scanned`() {
        let long = Matched.agentPath + String(repeating: "/x", count: 2000)

        #expect(Matched.found(long, .unknown(.notReported)) == nil)
    }
}
