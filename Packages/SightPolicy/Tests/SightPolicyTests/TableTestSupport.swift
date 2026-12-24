// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The inputs the compiler is tested with: a registry, a knowledge base and the bundled public suffix list, all on
/// reserved names (`.example`) and documentation addresses, except the suffix list's own real suffixes.
enum TableFixture {
    /// An agent and a bot that start on presets, an app the registry also names, and a second agent.
    static let registryJSON = """
    {"schema":1,"kind":"agents","sequence":7,"updated":"2026-12-10","agents":[
    {"key":"example-agent","name":"Example Agent","vendor":"Example Vendor","kind":"agent","surface":"cli",
     "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.agent"}],
     "modelHosts":["api.model.example","eu.api.model.example"],"defaultScope":"coding-agent"},
    {"key":"example-bot","name":"Example Bot","vendor":"Example Vendor","kind":"bot","surface":"service",
     "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM2","signingId":"com.example.bot"}],
     "modelHosts":[],"defaultScope":"assistant-bot"},
    {"key":"example-app","name":"Example App","vendor":"Example Vendor","kind":"app","surface":"desktop",
     "sessionRoot":false,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM3","signingId":"com.example.app"}],
     "modelHosts":["api.app.example"],"defaultScope":"model-only"},
    {"key":"other-agent","name":"Other Agent","vendor":"Example Vendor","kind":"agent","surface":"cli",
     "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM4","signingId":"com.example.other"}],
     "modelHosts":[],"defaultScope":"model-only"}
    ]}
    """

    static let registry: AgentRegistry = try! AgentRegistry(decoding: Array(registryJSON.utf8))

    /// A registry that lists nothing.
    static let emptyRegistry: AgentRegistry = try! AgentRegistry(decoding: Array("""
    {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[]}
    """.utf8))

    /// The bundled public suffix list, read from this checkout with its digest.
    static let suffixes: PublicSuffixList = {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightPolicyTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightPolicy
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent()
        let path = "Resources/Registry/public_suffix_list.dat"
        var bytes: [UInt8] = []
        do {
            bytes = try [UInt8](Data(contentsOf: root.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
        }
        return PublicSuffixList(bundled: bytes, sha256: Array(SHA256.hash(data: bytes)))
    }()

    static func service(
        _ key: String,
        _ category: String,
        domains: [String],
        shared: [String] = [],
        blocks: [String] = [],
        ports: [PortRange] = [],
        scoring: DestinationClasses.Scoring = []
    ) -> DestinationClasses.Service {
        try! DestinationClasses.Service(
            key: ServiceKey(key),
            category: CategoryKey(category),
            domains: domains.map(Fixture.domain),
            sharedDomains: shared.map(Fixture.domain),
            blocks: blocks.map(Address.range),
            ports: ports,
            scoring: scoring
        )
    }

    static let identity = DestinationClasses.Identity(sequence: 3, digest: (1 ... 32).map { UInt8($0) })!

    /// A small knowledge base: a code host with a block, a port and a shared domain; a registry; documentation; a
    /// paste site; a model provider; and an analytics service nested under the code host's domain.
    static let classes: DestinationClasses = try! DestinationClasses(identity: identity, services: [
        service(
            "example-code-host", "code-hosting",
            domains: ["code.example"], shared: ["pages.example"], blocks: ["198.51.100.0/24"],
            ports: [PortRange(22)], scoring: .lowersScore
        ),
        service(
            "example-registry",
            "package-registries",
            domains: ["registry.example", "pkg.example"],
            scoring: .lowersScore
        ),
        service("example-docs", "documentation", domains: ["docs.example"]),
        service("example-paste", "file-drop", domains: ["paste.example"], scoring: .movesDataOut),
        service(
            "example-model",
            "model-providers",
            domains: ["model.example"],
            blocks: ["2001:db8:aa::/48"],
            scoring: .lowersScore
        ),
        service("example-analytics", "analytics", domains: ["api.code.example"]),
    ])

    /// The registry file's identity, as the header carries it: the fixture's sequence and a made-up digest.
    static let registryIdentity = DataIdentity(sequence: 7, digest: (101 ... 132).map { UInt8($0) })!

    static let compiler = PolicyCompiler(
        registry: registry,
        registryIdentity: registryIdentity,
        classes: classes,
        suffixes: suffixes
    )

    static let app = try! AppSignature(team: "EXAMPLETM9", signingIdentifier: "com.example.editor")
    static let appActor = ActorRef.app(signature: app)
    static let botActor = try! ActorRef.agent(key: AgentKey(rawValue: "example-bot"))
    static let issued = PolicyTime(microseconds: 1_796_000_000_000_000)
    static let otherProject = ProjectID(rawValue: Fixture.id(0xB2))

    static func scopeID(_ last: Int) -> ScopeID {
        ScopeID(rawValue: Fixture.id(0x100 + last))
    }

    static func ruleID(_ last: Int) -> RuleID {
        RuleID(rawValue: Fixture.id(0x200 + last))
    }

    static func grantID(_ last: Int) -> GrantID {
        GrantID(rawValue: Fixture.id(0x300 + last))
    }

    static func root(pid: Int32, agent: AgentKey = Fixture.agent, rule: MatchRule = .codeSignature) -> SessionRoot {
        SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000 + Int64(pid)),
            agent: agent,
            rule: rule
        )
    }

    /// A policy that uses every kind of entry, subject, destination, verdict and setting.
    static let policy: Policy = {
        var codingScope = Preset.codingAgent.scope(id: scopeID(1), owner: Fixture.agentActor, project: Fixture.project)
        codingScope.never = [
            ScopeEntry(.domain(Fixture.domain("paste.example"))),
            ScopeEntry(.category(try! CategoryKey("file-drop"))),
            ScopeEntry(.range(Address.range("203.0.113.0/24")), ports: try! PortRange(1, 1023)),
        ]
        codingScope.alwaysAsk = [
            ScopeEntry(.host(Fixture.domain("upload.code.example"))),
            ScopeEntry(.address(Address.v6("2001:db8::7")), ports: PortRange(22)),
            ScopeEntry(.service(try! ServiceKey("example-analytics"))),
        ]
        codingScope.mayReach += [
            ScopeEntry(.domain(Fixture.domain("example.co.uk"))),
            ScopeEntry(.address(Address.v6("::ffff:192.0.2.44"))),
            ScopeEntry(.connectedServices),
        ]
        let defaultScope = Preset.modelOnly.scope(id: scopeID(2), owner: Fixture.agentActor, project: nil)
        var appScope = Preset.custom.scope(id: scopeID(3), owner: appActor, project: nil)
        appScope.mayReach = [ScopeEntry(.anywhere, direction: .inbound)]
        appScope.onNew = .note
        let trusted = Preset.trusted.scope(id: scopeID(4), owner: .system, project: nil)
        let rules = [
            Rule(
                id: ruleID(1),
                subject: .everyone,
                destination: ScopeEntry(.anywhere, ports: try! PortRange(6000, 6999), direction: .inbound),
                verdict: .stop
            ),
            Rule(
                id: ruleID(2),
                subject: Fixture.sessionSubject,
                destination: ScopeEntry(.address(Address.v4("192.0.2.9"))),
                verdict: .hold
            ),
            Rule(
                id: ruleID(3),
                subject: Fixture.projectSubject,
                destination: ScopeEntry(.service(try! ServiceKey("example-docs"))),
                verdict: .pass
            ),
            Rule(
                id: ruleID(4),
                subject: .actor(appActor),
                destination: ScopeEntry(.domain(Fixture.domain("tracker.example"))),
                verdict: .note
            ),
            Rule(
                id: ruleID(5),
                subject: .actor(Fixture.agentActor),
                destination: ScopeEntry(.ownModelProvider),
                verdict: .pass
            ),
            Rule(
                id: ruleID(6),
                subject: .actor(.system),
                destination: ScopeEntry(.range(Address.range("10.0.0.0/8")), direction: .inbound),
                verdict: .stop
            ),
        ]
        let grants = [
            try! Grant.forSession(
                id: grantID(1),
                root: Fixture.root,
                destination: .host(Fixture.domain("api.code.example")),
                issued: issued
            ),
            try! Grant(
                id: grantID(2),
                subject: .actor(appActor),
                destination: .address(Address.v4("192.0.2.80")),
                kind: .untilTime,
                issued: issued,
                expires: issued.adding(microseconds: 3_600_000_000)
            ),
            try! Grant(
                id: grantID(3),
                subject: .actor(Fixture.agentActor),
                destination: .address(Address.v6("2001:db8::80")),
                kind: .untilTime,
                issued: issued,
                expires: issued.adding(microseconds: 60_000_000)
            ),
        ]
        return Policy(
            generation: 3,
            mode: .guard,
            scopes: [codingScope, defaultScope, appScope, trusted],
            rules: rules,
            grants: grants,
            paused: Policy.Paused(actors: [Fixture.otherAgentActor, appActor], allAgents: false),
            settings: try! PolicySettings(
                noteFrom: 3,
                holdFrom: 6,
                holdTimeoutSeconds: 30,
                holdCapSeconds: 60,
                agentTimeout: .stop,
                appTimeout: .pass
            )
        )
    }()

    /// The fixture table's generation, which is not the policy's.
    static let generation: UInt64 = 42

    static let table: DecisionTable = try! compiler.compile(
        policy,
        generation: generation,
        sessions: sessions,
        history: history
    )

    /// The fixture policy's table as bytes.
    static let bytes: [UInt8] = TableEncoder.encode(table)
}

extension TableFixture {
    /// A session in a project, inside another agent's session, one cut short when its process came back to an agent
    /// it ran before (sessions left out, fewer than four listed), and one whose chain is full with sessions left out.
    static let sessions: [FlowSession] = [
        try! FlowSession(root: Fixture.root, kind: .agent, chain: .none, project: .known(Fixture.project)),
        try! FlowSession(
            root: root(pid: 77, agent: Fixture.otherAgent),
            kind: .agent,
            chain: SessionChain(sessions: [Fixture.root], leftOut: 0, isComplete: true),
            project: .unknown(.notReported)
        ),
        try! FlowSession(
            root: root(pid: 78, agent: AgentKey(rawValue: "example-bot"), rule: .executablePath),
            kind: .bot,
            chain: SessionChain(sessions: [root(pid: 5), root(pid: 6)], leftOut: 3, isComplete: false),
            project: .known(otherProject)
        ),
        try! FlowSession(
            root: root(pid: 79, agent: Fixture.otherAgent),
            kind: .agent,
            chain: SessionChain(sessions: (11 ... 14).map { root(pid: $0) }, leftOut: 2, isComplete: true),
            project: .unknown(.notReported)
        ),
    ]

    static func observed(_ text: String) -> HostName {
        HostName(ObservedString(text))!
    }

    /// An app the policy gives no scope: it is never scored, so what it reached is not kept.
    static let unscoredApp = ActorRef.app(signature: try! AppSignature(
        team: "EXAMPLETM7",
        signingIdentifier: "com.example.viewer"
    ))

    static let history = DestinationHistory(
        byActor: [
            Fixture.agentActor: [
                .service(try! ServiceKey("example-code-host")),
                .name(observed("cdn.static.example")),
                .name(observed("build_cache.example")),
                .name(observed("www.example.github.io")),
                .address(Address.v4("192.0.2.33")),
                .address(Address.v6("::ffff:192.0.2.34")),
            ],
            appActor: [.name(observed("Updates.Example.")), .address(Address.v6("2001:db8::33"))],
            unscoredApp: [.name(observed("viewer.example")), .address(Address.v4("192.0.2.99"))],
        ],
        onThisMac: [
            .service(try! ServiceKey("example-docs")),
            .name(observed("localhost")),
            .name(observed("co.uk")),
            .name(observed("a.b.static.example")),
            .address(Address.v4("192.0.2.35")),
        ],
        usualUpload: [Fixture.agentActor: 250_000, appActor: 4_000_000, unscoredApp: 9_000_000]
    )
}

extension PolicyCompiler {
    /// A compiler with the fixture registry's identity, for tests that do not look at it.
    init(registry: AgentRegistry, classes: DestinationClasses, suffixes: PublicSuffixList) {
        self.init(
            registry: registry,
            registryIdentity: TableFixture.registryIdentity,
            classes: classes,
            suffixes: suffixes
        )
    }

    /// The table at generation 1, for tests that do not look at the generation.
    func compile(
        _ policy: Policy,
        sessions: [FlowSession] = [],
        history: DestinationHistory = .none
    ) throws(CompileRefusal) -> DecisionTable {
        try compile(policy, generation: 1, sessions: sessions, history: history)
    }
}

extension DecisionTable {
    /// The same table with another header or other rules, for tests of checks on what a table says.
    func with(header: TableHeader? = nil, rules: [TableRule]? = nil) -> DecisionTable {
        DecisionTable(
            header: header ?? self.header,
            pool: pool,
            actors: actors,
            services: services,
            classes: classes,
            scopes: scopes,
            nameEntries: nameEntries,
            addressEntries: addressEntries,
            groupEntries: groupEntries,
            rules: rules ?? self.rules,
            grants: grants,
            sessions: sessions,
            knownNames: knownNames,
            knownAddresses: knownAddresses,
            usualUpload: usualUpload,
            paused: paused
        )
    }

    /// A table that holds only macOS, paused: the smallest a table can be, for tests that build bytes by hand.
    static func onlyMacOSPaused(header: TableHeader = TableFixture.table.header) -> DecisionTable {
        DecisionTable(
            header: header,
            pool: TablePool(),
            actors: [TableActor(kind: .system, first: 0, second: 0)],
            services: [],
            classes: [],
            scopes: [],
            nameEntries: [],
            addressEntries: [],
            groupEntries: [],
            rules: [],
            grants: [],
            sessions: [],
            knownNames: [],
            knownAddresses: [],
            usualUpload: [],
            paused: [0]
        )
    }
}

extension TablePool {
    /// Every string of the pool as a value of its own, read through the accessors, for tests that look for one.
    var strings: [TableString] {
        (0 ..< count).map { TableString(kind: kind($0), bytes: Array(bytes($0))) }
    }
}
