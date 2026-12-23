// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

// What the hold prompt's tests ask about. A prompt can only come from a queue (`HoldQueue`), so each is made by holding
// flows on one, as the filter does. The services and hosts are `KnowledgeFixture`'s and other names under `.example`.

/// Where a held flow goes.
enum HeldPlaces {
    static let address = InternetAddress.ipv4(203, 0, 113, 9)

    static func to(
        _ names: [(String, NameSource)] = [],
        at address: InternetAddress? = address,
        port: UInt16 = 443,
        _ direction: Observed<Direction> = .known(.outbound)
    ) -> FlowDestination {
        FlowDestination(
            names: names.map { ObservedHostName(name: ObservedString($0.0), source: $0.1) },
            remote: address.map { .known(Endpoint(address: $0, port: port)) } ?? .unknown(.notReported),
            direction: direction
        )
    }

    static func host(
        _ name: String,
        port: UInt16 = 443,
        _ direction: Observed<Direction> = .known(.outbound)
    ) -> FlowDestination {
        to([(name, .flow)], port: port, direction)
    }

    /// The guide's sample destination.
    static let drop = host("files.drop.example")

    /// On a domain of a service's own, and on one that many share.
    static let service = host("api.code.example")
    static let shared = host("someone.pages.code-host.example")

    /// A bound name the policy cannot hold, so its answer reaches the whole address, or nothing if that is not known.
    static let unusable = host("cdn_1.shared.example")
    static let unusableNowhere = to([("cdn_1.shared.example", .flow)], at: nil)

    static let bareAddress = to()

    /// An address, with a name that only the program gave.
    static let claimed = to([("claimed.example", .tlsClientHello)])

    static let nowhere = to(at: nil)

    static func thisMac(
        _ port: UInt16 = 5432,
        _ direction: Observed<Direction> = .known(.outbound)
    ) -> FlowDestination {
        to(at: .ipv4(127, 0, 0, 1), port: port, direction)
    }
}

/// Who holds a flow: the actor the policy reads, and the subject the words name.
struct HeldActor: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let actor: FlowActor
    let subject: Subject
    let project: Observed<ObservedString>?
    var isBrowser = false

    static let project = ProjectID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000a01") ?? UUID())
    static let signature = try? AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.app")

    /// A session of an agent of the bundled registry, by its own key.
    static func agent(
        _ name: String = "Claude Code",
        policy project: Observed<ProjectID> = .known(project),
        named projectName: Observed<ObservedString> = .known(ObservedString("acme-api")),
        rootRunning: Observed<Bool> = .known(true)
    ) throws -> HeldActor {
        let key = try BundledRegistry.entry(named: name).key
        return try HeldActor(
            testDescription: "\(name), root running \(rootRunning)",
            actor: .session(FlowSession(root: root(key), kind: .agent, chain: .none, project: project)),
            subject: Subjects.registered(name, rootRunning: rootRunning),
            project: projectName
        )
    }

    static func root(_ key: AgentKey, pid: Int32 = 4242) -> SessionRoot {
        SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000),
            agent: key,
            rule: .codeSignature
        )
    }

    /// An app with a signature the policy can name it by, or with none.
    static func app(_ name: String = "Zoom", signed: Bool = true, isBrowser: Bool = false) throws -> HeldActor {
        try HeldActor(
            testDescription: signed ? name : "\(name), not signed",
            actor: .app(signature: signed ? signature : nil),
            subject: Subjects.observed(name),
            project: nil,
            isBrowser: isBrowser
        )
    }

    static func system(_ strength: AttributionStrength = .observed) throws -> HeldActor {
        try HeldActor(
            testDescription: "macOS, \(strength)",
            actor: .system(strength: strength),
            subject: Subjects.system(strength: strength),
            project: nil
        )
    }

    static func program() throws -> HeldActor {
        try HeldActor(
            testDescription: "a program",
            actor: .program,
            subject: Subjects.observed("curl", kind: .program),
            project: nil
        )
    }

    static func notKnown() throws -> HeldActor {
        try HeldActor(testDescription: "not known", actor: .notKnown, subject: Subjects.notKnown(), project: nil)
    }
}

/// A queue that holds flows of one actor, and the words of its prompt.
struct HoldWords {
    static let base: DestinationKnowledgeBase? = try? KnowledgeFixture.read()

    private static let madeCompiler: PolicyCompiler? = {
        guard let registry = BundledRegistry.registry, let base else { return nil }
        return try? PolicyCompiler(
            registry: registry,
            registryIdentity: .none,
            knowledgeBase: base,
            knowledgeBaseDigest: [UInt8](repeating: 1, count: 32)
        )
    }()

    static func compiler() throws -> PolicyCompiler {
        try #require(madeCompiler, "the registry or the knowledge base was refused")
    }

    static let start = HoldMoment(steady: 5_000_000_000, wall: PolicyTime(microseconds: 1_796_000_000_000_000))

    var queue: HoldQueue
    let who: HeldActor
    /// Whether what held the flows certainly covers them.
    var isConfirmed = true
    private var made = 0
    private var flows: [ConnectionID] = []

    init(_ who: HeldActor, settings: PolicySettings = .standard) {
        self.who = who
        queue = HoldQueue(settings: settings, sight: .inSight)
    }

    private mutating func id() -> UUID {
        made += 1
        return UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012x", made)) ?? UUID()
    }

    /// Holds a flow of the actor, by another of its sessions when `actor` says so.
    mutating func hold(
        _ destination: FlowDestination,
        _ amount: HoldAmount = .atStart,
        reason: ReasonCode = .scored,
        by actor: FlowActor? = nil
    ) {
        let flow = ConnectionID(rawValue: id())
        flows.append(flow)
        _ = queue.hold(
            HeldFlow(
                flow: flow,
                key: FlowKey(
                    actor: actor ?? who.actor,
                    destination: destination,
                    transport: .tcp,
                    historyIsNotKept: who.isBrowser,
                    isOtherAccount: false
                ),
                process: .known(ProcessKey(pid: 77, startMicroseconds: 1_796_000_000_000_000)),
                isOtherAccount: false,
                isBrowser: who.isBrowser,
                reason: reason,
                rule: nil,
                amount: amount,
                paused: Self.start
            ),
            newHold: HoldID(rawValue: id())
        )
    }

    /// Closes every flow, as a program that gave up does.
    mutating func giveUp() {
        for index in flows.indices {
            close(index)
        }
    }

    /// Closes one flow, by the order they came in.
    mutating func close(_ index: Int) {
        _ = queue.flowClosed(flows[index], at: Self.start)
    }

    func facts(
        tool: ConnectionActivity.Tool = .subjectItself,
        subject: Subject? = nil,
        signals: [DecisionSignal] = []
    ) throws -> HoldPromptFacts {
        let prompt = try #require(queue.prompt)
        return try HoldPromptFacts(
            prompt: prompt,
            subject: subject ?? who.subject,
            tool: tool,
            project: who.project,
            decision: Self.decision(
                prompt.first.reason, isConfirmed: isConfirmed, actor: who.subject.kind, signals: signals
            )
        )
    }

    static func decision(
        _ reason: ReasonCode?,
        verdict: Verdict = .hold,
        isConfirmed: Bool = true,
        actor: Subject.Kind = .agent,
        signals: [DecisionSignal] = []
    ) throws -> DecisionFacts {
        try DecisionFacts(
            verdict: verdict,
            reason: reason,
            isConfirmed: isConfirmed,
            outer: nil,
            actor: actor,
            onNew: reason == .onNewFloor ? .hold : nil,
            history: .whole,
            signals: signals,
            hold: nil,
            canEnforce: .known(true)
        )
    }

    /// The words of the prompt as it stands.
    func text(
        tool: ConnectionActivity.Tool = .subjectItself,
        hasSinceExited: Bool = false,
        signals: [DecisionSignal] = [],
        context: SentenceContext = CopyGuideTimelineTests.context
    ) throws -> HoldText {
        try HoldText(
            facts(tool: tool, signals: signals).with(hasSinceExited: hasSinceExited),
            compiler: Self.compiler(),
            knowledgeBase: #require(Self.base),
            context: context
        )
    }

    /// The words of a prompt with one flow.
    static func text(
        _ who: HeldActor,
        to destination: FlowDestination = HeldPlaces.drop,
        _ amount: HoldAmount = .atStart,
        reason: ReasonCode = .scored,
        signals: [DecisionSignal] = []
    ) throws -> HoldText {
        var words = HoldWords(who)
        words.hold(destination, amount, reason: reason)
        return try words.text(signals: signals)
    }
}

extension HoldText {
    /// What one of the full-width answers says it does.
    func consequence(_ choice: HoldChoice) -> String? {
        choices.first { $0.choice == choice }?.consequence.text
    }

    /// Every sentence it holds, in the order the panel has them, details last.
    var everySentence: [Sentence] {
        let parts: [[Sentence?]] = [
            [held, who.name, who.project, who.tool, sentence],
            waiting,
            [place.name, place.service, place.caption],
            why.map(\.sentence),
            choices.flatMap { [$0.label, $0.consequence, $0.detail] },
            [scopeStep?.opens, scopeStep?.sentence, scopeStep?.confirm, scopeStep?.back, limit, pause],
            ([details.host, details.address].compactMap(\.self)).flatMap(\.lines).flatMap { [$0.text, $0.note] },
            [details.ports, details.reason],
            details.signals.map(\.sentence),
        ]
        return parts.flatMap(\.self).compactMap(\.self)
    }
}
