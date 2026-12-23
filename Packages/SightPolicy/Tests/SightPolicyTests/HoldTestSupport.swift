// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A clock the test moves by hand. Its wall clock can be set apart from the steady one, as a person can set a Mac's.
struct ManualClock {
    static let start: Int64 = 5_000_000_000

    private(set) var now = HoldMoment(
        steady: start,
        wall: PolicyTime(microseconds: 1_796_000_000_000_000)
    )

    mutating func advance(microseconds: Int64) {
        now = HoldMoment(steady: now.steady + microseconds, wall: now.wall.adding(microseconds: microseconds))
    }

    mutating func advance(seconds: Int64) {
        advance(microseconds: seconds * PolicyTime.microsecondsPerSecond)
    }

    /// Sets the wall clock on or back, as in System Settings. The steady clock does not move.
    mutating func setWall(bySeconds seconds: Int64) {
        now = HoldMoment(
            steady: now.steady,
            wall: now.wall.adding(microseconds: seconds * PolicyTime.microsecondsPerSecond)
        )
    }
}

/// Where a held flow goes, for tables.
enum Places {
    /// Two services on this Mac.
    static let database = onThisMac(5432)
    static let cache = onThisMac(6379)

    /// A host by a bound name the policy cannot hold.
    static let unheld = Fixture.named("cdn_1.shared.example")

    /// Neither a name nor an address.
    static let nowhere = Fixture.destination(address: nil)

    static func onThisMac(_ port: UInt16, _ direction: Observed<Direction> = .known(.outbound)) -> FlowDestination {
        Fixture.destination(address: Address.v4("127.0.0.1"), port: port, direction: direction)
    }

    /// A host by its bound name, at a port.
    static func host(_ name: String, port: UInt16) -> FlowDestination {
        Fixture.destination([Fixture.name(name)], port: port)
    }
}

/// Who a held flow is from, for tables.
enum Holder {
    static let app = try! AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.app")
    static let signedApp = FlowActor.app(signature: app)

    /// An app told apart from others by its number.
    static func otherApp(_ number: Int) -> FlowActor {
        .app(signature: otherSignature(number))
    }

    static func otherSignature(_ number: Int) -> AppSignature {
        try! AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.app\(number)")
    }

    /// A session of an agent, told apart by its pid.
    static func session(
        _ pid: Int32 = 4242,
        agent: AgentKey = Fixture.agent,
        kind: FlowActor.AgentKind = .agent,
        inside chain: SessionChain = .none,
        project: Observed<ProjectID> = .known(Fixture.project)
    ) -> FlowActor {
        try! .session(FlowSession(root: root(pid, agent: agent), kind: kind, chain: chain, project: project))
    }

    static func root(_ pid: Int32 = 4242, agent: AgentKey = Fixture.agent) -> SessionRoot {
        SessionRoot(process: process(pid), agent: agent, rule: .codeSignature)
    }

    static func process(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000)
    }
}

/// A hold queue on a manual clock, with identifiers that count up.
struct HoldBench {
    /// The fixture's registry and no service. The example agent starts on Coding agent there, the other on Model only.
    static let noServices = PolicyCompiler(
        registry: TableFixture.registry,
        registryIdentity: TableFixture.registryIdentity,
        classes: .none,
        suffixes: TableFixture.suffixes
    )

    var clock = ManualClock()
    var queue: HoldQueue
    /// Every flow that was put on each hold, as a prompt drawn at any moment would have them.
    private var flows: [HoldID: [ConnectionID]] = [:]
    private var made = 0

    init(settings: PolicySettings = .standard, sight: PromptSight = .inSight) {
        queue = HoldQueue(settings: settings, sight: sight)
    }

    private mutating func uuid() -> UUID {
        made += 1
        return Fixture.id(0x50000 + made)
    }

    /// A flow paused now.
    mutating func flow(
        _ actor: FlowActor = Holder.session(),
        to destination: FlowDestination = Fixture.named("drop.example"),
        process: Observed<ProcessKey> = .known(Holder.process(77)),
        isOtherAccount: Bool = false,
        isBrowser: Bool = false,
        reason: ReasonCode = .scored,
        rule: RuleID? = nil,
        amount: HoldAmount = .atStart
    ) -> HeldFlow {
        HeldFlow(
            flow: ConnectionID(rawValue: uuid()),
            key: FlowKey(
                actor: actor,
                destination: destination,
                transport: .tcp,
                historyIsNotKept: isBrowser,
                isOtherAccount: isOtherAccount
            ),
            process: process,
            isOtherAccount: isOtherAccount,
            isBrowser: isBrowser,
            reason: reason,
            rule: rule,
            amount: amount,
            paused: clock.now
        )
    }

    /// Holds a flow now.
    @discardableResult
    mutating func hold(_ held: HeldFlow) -> HoldAdmission {
        let admission = queue.hold(held, newHold: HoldID(rawValue: uuid()))
        if let request = admission.request {
            flows[request.hold, default: []].append(request.flow.flow)
        }
        return admission
    }

    /// Holds a flow now and gives the hold it waits on.
    mutating func wait(_ held: HeldFlow) throws -> HoldID {
        try #require(hold(held).request).hold
    }

    /// Answers a hold. The prompt had drawn every flow of it, and what the prompt shows now, unless said otherwise.
    @discardableResult
    mutating func answer(
        _ hold: HoldID,
        _ answer: HoldResolution.Answer,
        drawn: [ConnectionID]? = nil
    ) -> HoldReply {
        let drawn = drawn ?? (flows[hold] ?? []) + (queue.prompt?.drawn ?? [])
        let reply = queue.resolve(
            HoldResolution(hold: hold, drawn: drawn, answer: answer), at: clock.now,
            newHold: HoldID(rawValue: uuid())
        )
        for request in reply.left {
            flows[request.hold, default: []].append(request.flow.flow)
        }
        return reply
    }

    /// The Allow once of a prompt that had drawn every flow of the hold.
    func allowOnce(_ hold: HoldID) -> HoldResolution.Answer {
        .allowOnce(flows[hold] ?? [])
    }

    /// Allows every flow of a hold once.
    @discardableResult
    mutating func allowOnce(all hold: HoldID) -> HoldReply {
        answer(hold, allowOnce(hold))
    }

    /// Answers the shown prompt, as it stands, with one of its choices, with the grant it gives if the choice needs
    /// one.
    mutating func choose(_ choice: HoldChoice) throws -> HoldReply {
        let prompt = try #require(queue.prompt)
        return switch choice {
        case .keepStopped: answer(prompt.hold, .keepStopped)
        case .allowOnce: answer(prompt.hold, .allowOnce(prompt.flows))
        case .allowForSession: try answer(prompt.hold, .allowForSession(grant()))
        case .addToScope: answer(prompt.hold, .addToScope)
        }
    }

    /// Tells the queue now whether its prompt can be seen.
    @discardableResult
    mutating func setSight(_ sight: PromptSight) -> [HoldEnd] {
        queue.setSight(sight, at: clock.now)
    }

    /// Whether a flow like this one would be stopped by an earlier answer if it were held again.
    func isKeptStopped(_ held: HeldFlow) -> Bool {
        if case .keptStopped = queue.placement(of: held, key: HoldKey(held)) {
            true
        } else {
            false
        }
    }

    /// The stop for a flow let through for the reason it has, where what gave that reason surely covers the flow.
    func keptStop(letThrough flow: HeldFlow) -> KeptStop? {
        let finding = Finding(verdict: .pass, reason: flow.reason)
        return queue.keptStop(
            letThrough: flow, by: Decision(finding, isPersonsWord: flow.reason.isPersonsWord)
        )
    }

    @discardableResult
    mutating func look() -> [HoldEnd] {
        queue.advance(to: clock.now)
    }

    /// The change the shown prompt's choice makes now.
    func change(_ choice: HoldChoice, with compiler: PolicyCompiler = noServices) -> PolicyChange? {
        queue.prompt?.change(for: choice, at: clock.now.wall, with: compiler, startingFrom: .codingAgent) {
            Fixture.id(0x60001)
        }
    }

    /// The grant the shown prompt gives for the session.
    func grant() throws -> Grant {
        guard case let .grant(grant)? = change(.allowForSession) else {
            throw Missing()
        }
        return grant
    }

    /// The scope entry the shown prompt adds.
    func addition(with compiler: PolicyCompiler = noServices) throws -> ScopeAddition {
        guard case let .addition(addition)? = change(.addToScope, with: compiler) else {
            throw Missing()
        }
        return addition
    }

    struct Missing: Error {}
}

extension Policy {
    /// Puts a changed policy in force as the app must: it is admitted and compiled, and only then takes this one's
    /// place (policy-engine §8.3).
    mutating func store(
        _ changed: Policy,
        compiler: PolicyCompiler = TableFixture.compiler
    ) throws(CompileRefusal) {
        let admitted = try compiler.admit(changed, changedFrom: AdmittedPolicy(self))
        _ = try compiler.compile(admitted, generation: 1)
        self = changed
    }
}

/// Two flows made one after the other on a bench, for tables of what shares a hold.
struct FlowPair: Sendable, CustomTestStringConvertible {
    typealias Make = @Sendable (inout HoldBench) -> HeldFlow

    let testDescription: String
    let first: Make
    let second: Make

    init(_ description: String, _ first: @escaping Make, _ second: @escaping Make) {
        testDescription = description
        self.first = first
        self.second = second
    }
}

extension HoldAdmission {
    /// The request, if the flow waits.
    var request: HoldRequest? {
        if case let .waits(request) = outcome {
            request
        } else {
            nil
        }
    }

    /// The stop, if an earlier answer stopped the flow.
    var keptStop: KeptStop? {
        if case let .keptStopped(stop) = outcome {
            stop
        } else {
            nil
        }
    }
}

extension HoldEnd {
    /// Whether the person was asked about every flow that still waited on it, and there was one.
    var wasShown: Bool {
        flowsShown > 0 && flowsNotShown == 0
    }
}

extension HoldEnding {
    /// One of each ending, with both defaults.
    static let samples: [HoldEnding] = [
        .keptStopped, .allowedOnce, .allowedForSession(GrantID(rawValue: Fixture.id(0x60001))), .addedToScope,
        .stoppedByPause, .timedOut(.stop), .timedOut(.pass), .noApp(.stop), .noApp(.pass), .noRoom(.stop),
        .noRoom(.pass),
    ]
}
