// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// What an answer about a program is kept by (docs/engineering/actors-and-agents.md §5): a signature a program really
// ran with, or nothing. Each row changes one thing of a program that has one.

@Suite("The signature a program is known by")
struct ProgramSignatureTests {
    static let path = "/opt/example/bin/example-helper"
    static let team = "EXAMPLETM1"
    static let identifier = "com.example.helper"

    static func signature(
        at path: String = path,
        team: String? = team,
        id: String = identifier,
        validity: SignatureValidity = .anchoredToApple,
        adHoc: Bool = false,
        platform: Bool = false
    ) -> ProgramSignature? {
        ProgramSignature(of: Record.at(
            path, Record.signing(team: team, id: id, validity: validity, adHoc: adHoc, platform: platform)
        ))
    }

    @Test func `a program signed by a team has one, and it is the team and the identifier alone`() throws {
        let signature = try #require(Self.signature())

        #expect(signature.team.untrusted == Self.team)
        #expect(signature.signingIdentifier.untrusted == Self.identifier)
        #expect(signature == Self.signature(at: "/Applications/Example Moved.app/Contents/MacOS/renamed"))
        #expect(signature == ProgramSignature(storedTeam: Self.team, storedIdentifier: Self.identifier))
    }

    @Test func `only the matcher's signature rule can name an app`() throws {
        let matcher = try File.matcher(File.file(agents: [
            File.entry(kind: "app", sessionRoot: false, match: [
                File.signature(id: "com.example.Kit"), File.signature(id: "com.example.other"), File.path(),
            ]),
            File.entry(key: "helper", sessionRoot: false, match: [File.signature()]),
        ]))
        let apps = AgentMatcher.Apps(matcher.registry.entries)
        let signed = Record.signing(id: "com.example.Kit")
        let cut = signed.map { signing in
            var cut = signing
            cut.signingIdentifier = Record.truncated("com.example.Kit")
            return cut
        }
        #expect(apps.recognize(signed)?.kind == .app)
        for signature in [
            signed, Record.signing(id: "com.example.other"), Record.signing(), cut,
            Record.signing(id: "com.example.kit"), Record.signing(id: "com.example.\u{212A}it"),
            Record.signing(id: "com.example.Kit", adHoc: true), Record.signing(id: "com.example.Kit", platform: true),
            Record.signing(team: nil, id: "com.example.Kit"), .unknown(.notReported),
        ] {
            let match = matcher.recognize(Record.at(Matched.agentPath, signature))
            let expected = match?.rule == .codeSignature && match?.entry.kind == .app ? match?.entry : nil
            #expect(apps.recognize(signature) == expected)
        }
    }

    /// A program with one thing about it that leaves nothing to know it by.
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let process: ObservedProcess

        init(_ name: String, _ process: ObservedProcess) {
            self.name = name
            self.process = process
        }

        /// The program, with another signature.
        init(
            _ name: String,
            team: String? = ProgramSignatureTests.team,
            id: String = ProgramSignatureTests.identifier,
            validity: SignatureValidity = .anchoredToApple,
            adHoc: Bool = false,
            platform: Bool = false
        ) {
            self.init(name, Record.at(
                ProgramSignatureTests.path,
                Record.signing(team: team, id: id, validity: validity, adHoc: adHoc, platform: platform)
            ))
        }

        var testDescription: String {
            name
        }
    }

    static let withNone: [Row] = [
        Row("a signature not reported", Record.at(path)),
        Row("a program that nobody signed", Record.at(path, .known(.ofNobody))),
        Row("a signature not checked", validity: .notChecked),
        Row("a signature not valid", validity: .invalid),
        Row("a valid signature with no Apple anchor", validity: .validWithoutAppleAnchor),
        Row("an ad hoc signature", adHoc: true),
        Row("a part of macOS", platform: true),
        Row("no team", team: nil),
        Row("an empty team", team: ""),
        Row("a team of nine", team: "EXAMPLETM"),
        Row("a team of eleven", team: "EXAMPLETM12"),
        Row("a team in lower case", team: "exampletm1"),
        Row("a team with a Kelvin sign for its K", team: "EXAMPLET\u{212A}"),
        Row("no identifier", id: ""),
        Row("an identifier with a space", id: "com.example helper"),
        Row("an identifier that is a path", id: "/opt/example/bin/example-helper"),
        Row("an identifier with a NUL in it", id: "com.example\0/helper"),
        Row("an identifier with a line break at its end", id: "com.example.helper\n"),
        Row("an identifier with a Cyrillic letter", id: "com.ex\u{0430}mple.helper"),
        Row("an identifier with a combining mark", id: "com.example.helper\u{0301}"),
        Row("an identifier over 256 bytes", id: String(repeating: "a", count: 257)),
        Row("an identifier that was cut", id: String(repeating: "a", count: ObservedString.byteLimit + 1)),
        Row("a path not reported", Record.process(path: .unknown(.notReported), signing: Record.signing())),
        Row("a path that was cut", Record.at(
            "/opt/" + String(repeating: "a", count: ObservedString.byteLimit), Record.signing()
        )),
        Row("a shell", Record.at("/opt/example/bin/zsh", Record.signing())),
        Row("an interpreter", Record.at("/opt/example/bin/node", Record.signing())),
        Row("an interpreter with a version", Record.at("/opt/example/bin/python3.13", Record.signing())),
        Row("a launcher", Record.at("/opt/example/bin/npx", Record.signing())),
        Row("an interpreter in an app's bundle", Record.at(
            "/Applications/Example Chat.app/Contents/Resources/node", Record.signing()
        )),
        // Under another file name, an interpreter is still signed as what it is.
        Row("an interpreter signed as node", id: "node"),
        Row("an interpreter signed as python3", id: "python3"),
        Row("an interpreter signed with its version", id: "python3.13"),
        Row("a shell signed as one", id: "bash"),
        Row("a launcher signed as one, in capitals", id: "Env"),
    ]

    @Test(arguments: withNone)
    func `a program has none unless every rule holds`(_ row: Row) {
        #expect(ProgramSignature(of: row.process) == nil)
    }

    /// The file at a path, which need not run, with what a check of it gave.
    static func signature(ofFileOf process: ObservedProcess) -> ProgramSignature? {
        guard case let .known(path) = process.executablePath, case let .known(signing) = process.signing else {
            return nil
        }
        return ProgramSignature(ofProgramAt: path, signing: signing)
    }

    @Test(arguments: withNone.filter { $0.process.executablePath.isKnown && $0.process.signing.isKnown })
    func `a file at a path has none unless every rule holds, as for a process`(_ row: Row) {
        #expect(Self.signature(ofFileOf: row.process) == nil)
    }

    @Test func `a file at a path has the signature its process has`() throws {
        let process = Record.at(Self.path, Record.signing(team: Self.team, id: Self.identifier))
        let signature = try #require(Self.signature(ofFileOf: process))
        #expect(signature == ProgramSignature(of: process))
    }

    /// The first is a stated limit: an interpreter whose maker signed it under an identifier of its own, and which runs
    /// under another file name, cannot be told from any other program.
    @Test(arguments: ["com.example.node", "node-helper", "example-python3", "nodes"])
    func `an identifier that only contains an interpreter's name is a program's own`(identifier: String) {
        #expect(Self.signature(id: identifier) != nil)
    }

    @Test func `every check of a signature is accounted for, and one of them gives a program a signature`() {
        #expect(SignatureValidity.allCases.filter { Self.signature(validity: $0) != nil } == [.anchoredToApple])
    }

    @Test(arguments: [
        ("a path", "/opt/example/bin/example-helper"),
        ("nothing", ""),
        ("a NUL", "com.example\0/helper"),
        ("too much", String(repeating: "a", count: 257)),
        ("a pattern", "com.example.*"),
        ("a query", "x' OR '1'='1"),
    ])
    func `what was stored is read by the same rules`(name: String, identifier: String) {
        #expect(ProgramSignature(storedTeam: Self.team, storedIdentifier: identifier) == nil, "\(name)")
        #expect(ProgramSignature(storedTeam: identifier, storedIdentifier: Self.identifier) == nil, "\(name)")
    }

    @Test func `the longest identifier a registry could list is one, and comes back from the store as it was`() throws {
        let longest = String(repeating: "a", count: RegistryLimits.stringBytes)
        let signature = try #require(Self.signature(id: longest))

        #expect(ProgramSignature(storedTeam: Self.team, storedIdentifier: longest) == signature)
    }

    @Test func `two that differ in one byte or in letter case are two`() throws {
        let one = try #require(Self.signature())
        let others = try [
            #require(Self.signature(id: "com.example.Helper")),
            #require(Self.signature(id: "com.example.helpes")),
            #require(Self.signature(id: "com.example.helper.")),
            #require(Self.signature(team: "EXAMPLETM2")),
        ]

        #expect(!others.contains(one))
        #expect(Set(others + [one]).count == 5)
    }

    @Test func `printing one names nobody`() throws {
        let signature = try #require(Self.signature())
        var dumped = ""
        dump(signature, to: &dumped)

        for text in ["\(signature)", String(reflecting: signature), dumped] {
            #expect(!text.contains(Self.team) && !text.contains(Self.identifier), "\(text)")
        }
    }
}

/// What the registry says of a signature, for the person's answers that stand beside it.
@Suite("The registry and a signature")
struct MatcherSignatureTests {
    static func signature(_ identifier: String, team: String = "EXAMPLETM1") throws -> ProgramSignature {
        try #require(ProgramSignature(storedTeam: team, storedIdentifier: identifier))
    }

    @Test func `an entry is found by its signature rule, whatever its kind`() throws {
        let matcher = Matched.matcher

        #expect(try matcher.entry(signedBy: Self.signature("com.example.agent"))?.key.rawValue == "example-agent")
        #expect(
            try matcher.entry(signedBy: Self.signature("com.example.runtime", team: "EXAMPLETM2"))?.key.rawValue
                == "example-runtime"
        )
        #expect(try matcher.entry(signedBy: Self.signature("com.example.runtime")) == nil)
        #expect(try matcher.entry(signedBy: Self.signature("com.example.other")) == nil)
    }

    /// Whether a file of these entries could start a session from a signature.
    static func mayStart(_ team: String, _ identifier: String, entries: [JSONValue]) throws -> Bool {
        try File.matcher(File.file(agents: .array(entries))).mayStartSession(from: signature(identifier, team: team))
    }

    static let agent = File.entry(match: [File.signature(), File.path()])
    static let pathAgent = File.entry(
        key: "example-path-agent", match: [File.path(directory: "/opt/example/tools", name: "example-path-agent")]
    )
    static let app = File.entry(
        key: "example-runtime", kind: "app", sessionRoot: false,
        match: [File.signature(team: "EXAMPLETM2", id: "com.example.runtime"), File.path(name: "example-runtime")]
    )

    @Test func `a session may start from a signature by its own rule, or by a path no other team is known at`() throws {
        // By its own rule.
        #expect(try Self.mayStart("EXAMPLETM1", "com.example.agent", entries: [Self.agent]))
        // The same team at the agent's path, under another identifier.
        #expect(try Self.mayStart("EXAMPLETM1", "com.example.other", entries: [Self.agent]))
        // Another team is not taken for the agent at its path.
        #expect(try !Self.mayStart("EXAMPLETM3", "com.example.other", entries: [Self.agent]))
        // Anyone is, at the path of an agent with no signature.
        #expect(try Self.mayStart("EXAMPLETM3", "com.example.other", entries: [Self.agent, Self.pathAgent]))
        // An app starts none by its rule, though a file at the path agent's place would start one.
        #expect(try !Self.mayStart("EXAMPLETM2", "com.example.runtime", entries: [Self.app, Self.pathAgent]))
        #expect(try !Self.mayStart("EXAMPLETM2", "com.example.other", entries: [Self.app]))
    }

    @Test func `it says no only where the matcher starts none at any path`() throws {
        let entries = [Self.agent, Self.pathAgent, Self.app]
        let paths = [
            "/opt/example/bin/example-agent", "/opt/example/tools/example-path-agent",
            "/opt/example/bin/example-runtime", "/opt/example/elsewhere",
        ]
        var answers: Set<Bool> = []
        for file in [entries, [Self.agent, Self.app], [Self.pathAgent], [Self.app], []] {
            let matcher = try File.matcher(File.file(agents: .array(file)))
            for team in ["EXAMPLETM1", "EXAMPLETM2", "EXAMPLETM3"] {
                for identifier in ["com.example.agent", "com.example.runtime", "com.example.other"] {
                    let starts = paths.contains {
                        matcher.sessionRoot(Record.at($0, Record.signing(team: team, id: identifier))) != nil
                    }
                    #expect(
                        try matcher.mayStartSession(from: Self.signature(identifier, team: team)) == starts,
                        "\(team) \(identifier) with \(file.count) entries"
                    )
                    answers.insert(starts)
                }
            }
        }
        #expect(answers == [true, false])
    }
}
