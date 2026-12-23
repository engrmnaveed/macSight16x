// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
@testable import SightUI
import Testing

/// The holds the prompt's samples stand for (`HoldSamples`), each made by holding flows on a queue as the filter does,
/// and worded as the app words a prompt. The people's names for things are the samples' own; the services are made up,
/// or the copy guide's; the addresses are from the documentation ranges.
struct HoldSampleFacts {
    static let start = HoldMoment(steady: 5_000_000_000, wall: PolicyTime(microseconds: 1_796_000_000_000_000))

    /// The services the samples name, each with a domain of its own, and nothing else.
    static let knowledgeBase: DestinationKnowledgeBase? = {
        let longDomain = ConnectionSamples.longHost.split(separator: ".").suffix(2).joined(separator: ".")
        let services = [
            ("github", "GitHub", "github.com"), ("example-packages", ConnectionSamples.longService, longDomain),
        ].map { key, name, domain in
            """
            {"key":"\(key)","name":"\(name)","owner":"\(name)","category":"code-hosting",\
            "description":"Hosts code for the samples.","domains":["\(domain)"],"sharedDomains":[],\
            "sources":["https://sources.example/samples"]}
            """
        }
        let file = """
        {"schema":1,"kind":"destinations","sequence":1,"updated":"2026-12-24",\
        "services":[\(services.joined(separator: ","))]}
        """
        return try? DestinationKnowledgeBase(decoding: Array(file.utf8), suffixes: ActivityDemoTests.suffixes)
    }()

    static let compiler: PolicyCompiler? = {
        guard let registry = ActivityDemoTests.registry, let knowledgeBase else { return nil }
        return try? PolicyCompiler(
            registry: registry, registryIdentity: .none,
            knowledgeBase: knowledgeBase, knowledgeBaseDigest: [UInt8](repeating: 3, count: 32)
        )
    }()

    // MARK: One hold

    private(set) var queue = HoldQueue(settings: .standard, sight: .inSight)
    let subject: Subject
    let project: Observed<ObservedString>?
    /// The flow's actor, for its process number where it is a session.
    private let actor: (Int32) throws -> FlowActor
    private var flows: [ConnectionID] = []
    private var made = 0

    var tool = ConnectionActivity.Tool.subjectItself
    var signals: [DecisionSignal] = []
    var hasSinceExited = false

    private init(
        _ subject: Subject,
        project: Observed<ObservedString>?,
        actor: @escaping (Int32) throws -> FlowActor
    ) {
        self.subject = subject
        self.project = project
        self.actor = actor
    }

    /// Claude Code as the registry names it, or a program by another name in its place, in a project.
    static func agent(named name: String? = nil, in project: String = "acme-api") throws -> HoldSampleFacts {
        let registry = try #require(ActivityDemoTests.registry, "the bundled registry was refused")
        let entry = try #require(registry.entries.first { $0.name.untrusted == "Claude Code" })
        let subject = try Subject(
            id: ActorID(), session: SessionID(), kind: .agent,
            name: name.map { .observed(ObservedString($0)) } ?? .registered(entry),
            basis: Subject.Basis(
                strength: .observed, rule: name == nil ? .codeSignature : nil, sessionRootRunning: .known(true)
            )
        )
        return HoldSampleFacts(subject, project: .known(ObservedString(project))) { pid in
            try session(entry.key, pid, .agent, .known(Held.project))
        }
    }

    /// OpenClaw, whose project is not known.
    static func bot() throws -> HoldSampleFacts {
        let subject = try Subject(
            id: ActorID(), session: SessionID(), kind: .bot, name: .observed(ObservedString("OpenClaw")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
        return HoldSampleFacts(subject, project: .unknown(.notReported)) { pid in
            try session(AgentKey(rawValue: "openclaw"), pid, .bot, .unknown(.notReported))
        }
    }

    static func app(_ name: String) throws -> HoldSampleFacts {
        let subject = try Subject(
            id: ActorID(), session: nil, kind: .app, name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
        )
        return HoldSampleFacts(subject, project: nil) { _ in
            try .app(signature: AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.app"))
        }
    }

    private static func session(
        _ agent: AgentKey,
        _ pid: Int32,
        _ kind: FlowActor.AgentKind,
        _ project: Observed<ProjectID>
    ) throws -> FlowActor {
        let root = SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000), agent: agent, rule: .codeSignature
        )
        return try .session(FlowSession(root: root, kind: kind, chain: .none, project: project))
    }

    // MARK: Its flows

    private mutating func id() -> UUID {
        made += 1
        return UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012x", made)) ?? UUID()
    }

    /// Holds a flow to a host or to an address with no name, or to a place that cannot be seen, by the session with
    /// this process number.
    mutating func hold(
        _ host: String? = nil,
        at address: InternetAddress?,
        port: UInt16 = 443,
        _ amount: HoldAmount = .atStart,
        reason: ReasonCode = .scored,
        by pid: Int32 = 4242
    ) throws {
        let flow = ConnectionID(rawValue: id())
        flows.append(flow)
        let held = try HeldFlow(
            flow: flow,
            key: FlowKey(
                actor: actor(pid),
                destination: FlowDestination(
                    names: host.map { [ObservedHostName(name: ObservedString($0), source: .flow)] } ?? [],
                    remote: address.map { .known(Endpoint(address: $0, port: port)) } ?? .unknown(.notReported),
                    direction: .known(.outbound)
                ),
                transport: .tcp,
                historyIsNotKept: false,
                isOtherAccount: false
            ),
            process: .known(ProcessKey(pid: 77, startMicroseconds: 1_796_000_000_000_000)),
            isOtherAccount: false,
            isBrowser: false,
            reason: reason,
            rule: nil,
            amount: amount,
            paused: Self.start
        )
        guard case .waits = queue.hold(held, newHold: HoldID(rawValue: id())).outcome else {
            Issue.record("a sample flow does not wait")
            return
        }
    }

    mutating func giveUp() {
        for flow in flows {
            _ = queue.flowClosed(flow, at: Self.start)
        }
    }

    // MARK: Its words

    func text() throws -> HoldText {
        try text(of: #require(queue.prompt))
    }

    /// The words of a prompt of this subject's flows, on whichever queue they wait.
    func text(of prompt: HoldPrompt) throws -> HoldText {
        let decision = try DecisionFacts(
            verdict: .hold, reason: prompt.first.reason, isConfirmed: true, outer: nil, actor: subject.kind, onNew: nil,
            history: .whole, signals: signals, hold: nil, canEnforce: .known(true)
        )
        return try HoldText(
            HoldPromptFacts(
                prompt: prompt, subject: subject, tool: tool, project: project, decision: decision,
                hasSinceExited: hasSinceExited
            ),
            compiler: #require(Self.compiler, "the registry or the sample services were refused"),
            knowledgeBase: #require(Self.knowledgeBase),
            context: ConnectionSampleFacts.context
        )
    }
}

// MARK: - The samples' holds

extension HoldSampleFacts {
    static let drop = InternetAddress.ipv4(203, 0, 113, 77)
    static let dropHost = "files.drop.example"
    static let upload = HoldAmount.midFlow(alreadySent: 0, attempted: .known(1_200_000))

    /// The frame's three signals. The sample day's own hold has a fourth, which comes before the last
    /// (`DemoHoldWordsTests`).
    static func frameSignals() throws -> [DecisionSignal] {
        try [
            DecisionSignal(.sensitiveRead(.awsCredentials, before: .seconds(12)), points: 4),
            DecisionSignal(.upload(1_200_000, .moreThanKnownUsual, .new), points: 3),
            DecisionSignal(.newForMac(historyComplete: true), points: 1),
        ]
    }

    /// curl's upload of 1.2 MB in Claude Code's session in acme-api.
    static func uploading() throws -> HoldSampleFacts {
        var hold = try agent()
        hold.tool = .named(ObservedString("curl"))
        hold.signals = try frameSignals()
        try hold.hold(dropHost, at: drop, upload)
        return hold
    }

    static func severalConnections() throws -> HoldSampleFacts {
        var hold = try uploading()
        try hold.hold(dropHost, at: drop, port: 8443, .midFlow(alreadySent: 48000, attempted: .unknown(.notReported)))
        try hold.hold(dropHost, at: drop)
        for other in [5151, 5252] as [Int32] {
            try hold.hold(dropHost, at: drop, by: other)
        }
        return hold
    }

    static func gaveUp() throws -> HoldSampleFacts {
        var hold = try uploading()
        hold.giveUp()
        return hold
    }

    static func exited() throws -> HoldSampleFacts {
        var hold = try uploading()
        hold.hasSinceExited = true
        return hold
    }

    static func address() throws -> HoldSampleFacts {
        var hold = try app("Zoom")
        try hold.hold(at: .ipv4(198, 51, 100, 24), reason: .rule)
        return hold
    }

    static func nowhere() throws -> HoldSampleFacts {
        var hold = try bot()
        try hold.hold(at: nil, reason: .destinationNotKnown)
        try hold.hold(at: nil, reason: .destinationNotKnown)
        return hold
    }

    static func service() throws -> HoldSampleFacts {
        var hold = try bot()
        hold.signals = try [DecisionSignal(.newForActor(historyComplete: true), points: 2)]
        try hold.hold("api.github.com", at: .ipv4(192, 0, 2, 41))
        return hold
    }

    /// As many connections as one hold takes, each on a port of its own, and as many other sessions' holds beside it as
    /// one actor may have.
    static func long(_ program: String = "Nothing leaves Keep stopped is the one t") throws -> HoldSampleFacts {
        var hold = try agent(named: program, in: ConnectionSamples.longProject)
        hold.tool = .named(ObservedString(ConnectionSamples.longProgram))
        hold.signals = try frameSignals()
        let address = InternetAddress.ipv6(high: 0x2001_0DB8_85A3_4D5E, low: 0x1319_8A2E_9370_7334)
        let ports: [UInt16] = [65535, 22, 80, 443] + (4 ..< 32).map { UInt16(50000 + $0 * 317) }
        for (place, port) in ports.enumerated() {
            let amount = place == 0 ? upload : place == 1
                ? HoldAmount.midFlow(alreadySent: 48000, attempted: .unknown(.notReported)) : .atStart
            try hold.hold(ConnectionSamples.longHost, at: address, port: port, amount)
        }
        for other in 0 ..< 15 {
            try hold.hold(ConnectionSamples.longHost, at: address, by: 5000 + Int32(other))
        }
        return hold
    }
}
