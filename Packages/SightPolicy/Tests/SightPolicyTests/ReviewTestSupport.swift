// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A review queue on a manual clock, with the policy its actions change. The caller's part, working out a change on the
/// policy in force, checking and saving it, is `take` and `undo` here.
struct ReviewBench {
    static let day = 24 * 60 * 60 * PolicyTime.microsecondsPerSecond

    /// A service with two domains of its own and one it shares, and a service with one.
    static let services = [
        KnowledgeService(
            "example-packages", .packageRegistries,
            domains: ["packages.example", "packages-files.example"],
            shared: ["packages-pages.example"]
        ),
        KnowledgeService("example-code", .codeHosting, domains: ["code.example"]),
    ]

    var flows = HoldBench()
    var queue = ReviewQueue()
    var policy: Policy
    var live: Set<SessionRoot> = [Holder.root(), Holder.root(1), Holder.root(2)]
    /// The projects of the sessions that are not in the example project.
    var projects: [SessionRoot: Observed<ProjectID>] = [:]
    /// What the sessions that were started inside others were started inside.
    var chains: [SessionRoot: SessionChain] = [:]
    var compiler = HoldBench.noServices
    private var made = 0

    init(scopes: [Scope] = [], grants: [Grant] = [], rules: [Rule] = []) {
        policy = CompileCase.policy(scopes: scopes, rules: rules, grants: grants)
    }

    /// The bench with the services above, read by the knowledge base's own reader.
    static func withServices(scopes: [Scope] = []) throws -> ReviewBench {
        var bench = ReviewBench(scopes: scopes)
        bench.compiler = try KnowledgeBaseFixture.compiler(services)
        return bench
    }

    private mutating func id() -> ReviewItemID {
        made += 1
        return ReviewItemID(rawValue: Fixture.id(0x70000 + made))
    }

    // MARK: What comes in

    /// Queues what became of a flow decided now.
    @discardableResult
    mutating func see(_ flow: HeldFlow, _ verdict: Verdict = .note) throws -> [ReviewedItem] {
        let item = try #require(ReviewItem(id: id(), flow, decided: verdict))
        return queue.add(item)
    }

    /// Queues a note of a flow to a host, made now.
    @discardableResult
    mutating func note(_ host: String, by actor: FlowActor = Holder.session()) throws -> [ReviewedItem] {
        try see(flows.flow(actor, to: Fixture.named(host)))
    }

    /// Holds more flows of the example session to the example host, now.
    mutating func hold(more count: Int) {
        for _ in 0 ..< count {
            flows.hold(flows.flow())
        }
    }

    /// Queues what holds that ended leave.
    @discardableResult
    mutating func end(_ ends: [HoldEnd]) -> [ReviewedItem] {
        // Nothing is said of more flows than there were.
        #expect(ends.allSatisfy { $0.flowsShown + $0.flowsNotShown <= $0.joined })
        var left: [ReviewedItem] = []
        for end in ends {
            left += queue.add(ReviewItem(id: id(), end))
        }
        return left
    }

    // MARK: What the person does

    /// A session as the policy is compiled with it.
    private func session(_ root: SessionRoot) -> FlowSession {
        try! FlowSession(
            root: root, kind: .agent, chain: chains[root] ?? .none, project: projects[root] ?? .known(Fixture.project)
        )
    }

    var context: ReviewContext {
        ReviewContext(moment: flows.clock.now.wall, sessions: live.map(session), compiler: compiler)
    }

    var cards: [ReviewCard] {
        queue.cards(in: policy, context)
    }

    /// What each item offers under the policy in force, in the queue's order.
    var offers: [[ReviewAction]] {
        let reading = PolicyReading(policy, context)
        return queue.items.map { reading.choices(for: $0).offers }
    }

    /// Asks for an action on the items, or on all of them.
    func propose(_ action: ReviewAction, for items: [ReviewItemID]? = nil) throws(ReviewRefusal) -> ReviewProposal {
        var next = 0x80000 + made * 0x1000
        return try queue.propose(action, for: items ?? queue.items.map(\.id), context) {
            next += 1
            return Fixture.id(next)
        }
    }

    /// What an action on the items, or on all of them, would do now.
    func change(_ action: ReviewAction, for items: [ReviewItemID]? = nil) throws(ReviewRefusal) -> ReviewChange {
        try queue.change(policy, by: propose(action, for: items))
    }

    /// Works out what was asked for on the policy in force, saves that and counts the items as decided. If either is
    /// refused, nothing is taken.
    @discardableResult
    mutating func store(_ proposal: ReviewProposal) throws -> [ReviewedItem] {
        let change = try queue.change(policy, by: proposal)
        try policy.store(change.policy, compiler: compiler)
        made += 1
        return try queue.accept(change)
    }

    /// Takes an action on the items, or on all of them.
    @discardableResult
    mutating func take(_ action: ReviewAction, for items: [ReviewItemID]? = nil) throws -> [ReviewedItem] {
        try store(propose(action, for: items))
    }

    /// Whether there is an action to undo.
    var canUndo: Bool {
        queue.proposeUndo(context) != nil
    }

    /// Undoes the last action. A failure if there is none.
    @discardableResult
    mutating func undo() throws -> [ReviewedItem] {
        try store(#require(queue.proposeUndo(context)))
    }

    // MARK: What the filter does

    /// The verdict the compiled policy gives a flow of the example agent now, with the score left out.
    func verdict(
        _ host: String,
        session: SessionRoot = Holder.root(),
        compiler other: PolicyCompiler? = nil
    ) throws -> Verdict {
        let sessions = [Holder.root(), Holder.root(1), Holder.root(2)].map(self.session)
        let table = try (other ?? compiler).compile(policy, generation: 1, sessions: sessions)
        return TableReference(table).verdict(flow(.session(self.session(session)), to: Fixture.named(host)))
    }

    /// The verdict a policy would give the flow of an item now, with the score left out. A session that has ended is
    /// taken as its flow was seen. A grant for a session ends with it.
    func verdict(_ policy: Policy, _ item: ReviewItem, isNew: Bool = false) throws -> Verdict {
        var actor = item.record.actor
        var policy = policy
        var sessions = live.map(session)
        if let seen = actor.asSession {
            if live.contains(seen.root) {
                actor = .session(session(seen.root))
            } else {
                sessions.append(seen)
            }
        }
        policy.grants.removeAll { grant in
            guard case let .session(root) = grant.subject.kind else { return false }
            return !live.contains(root)
        }
        var flow = try flow(actor, to: #require(item.record.place.destination))
        flow.newForActor = isNew ? .new : .notNew
        return try TableReference(compiler.compile(policy, generation: 1, sessions: sessions)).verdict(flow)
    }

    private func flow(_ actor: FlowActor, to destination: FlowDestination) -> TableReference.Flow {
        TableReference.Flow(
            // No scope, rule or grant can name such a program, and the reference looks an actor up by its name.
            actor: actor.policyOwner ?? .app(signature: Holder.otherSignature(99)),
            session: actor.asSession?.root,
            destination: destination,
            now: flows.clock.now.wall
        )
    }
}

extension FlowActor {
    /// The session, if it is one.
    var asSession: FlowSession? {
        guard case let .session(session) = self else { return nil }
        return session
    }
}

extension Policy {
    /// What the policy says, without the number that only counts its versions.
    var content: Policy {
        var content = self
        content.generation = 0
        return content
    }
}
