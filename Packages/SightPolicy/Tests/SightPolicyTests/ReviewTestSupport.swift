// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A review queue on a manual clock, with the policy its actions change. The caller's part, checking and saving what
/// a proposal gives, is `take` and `undo` here.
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
    var compiler = HoldBench.noServices
    var presets: [ActorRef: PresetKey] = [:]
    private var made = 0

    init(scopes: [Scope] = [], grants: [Grant] = []) {
        policy = CompileCase.policy(scopes: scopes, grants: grants)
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

    /// Queues what holds that ended leave.
    @discardableResult
    mutating func end(_ ends: [HoldEnd]) -> [ReviewedItem] {
        var left: [ReviewedItem] = []
        for end in ends {
            left += queue.add(ReviewItem(id: id(), end))
        }
        return left
    }

    /// A session as the policy is compiled with it.
    private func session(_ root: SessionRoot) -> FlowSession {
        try! FlowSession(root: root, kind: .agent, chain: .none, project: projects[root] ?? .known(Fixture.project))
    }

    var context: ReviewContext {
        ReviewContext(
            moment: flows.clock.now.wall, sessions: live.map(session), compiler: compiler, presets: presets
        )
    }

    /// What an action on the items, or on all of them, would do.
    func propose(_ action: ReviewAction, for items: [ReviewItemID]? = nil) throws(ReviewRefusal) -> ReviewProposal {
        var next = 0x80000 + made * 0x100
        return try queue.propose(action, for: items ?? queue.items.map(\.id), in: policy, context) {
            next += 1
            return Fixture.id(next)
        }
    }

    /// Takes an action: proposes it, puts the policy it gives in force and counts the items as decided. If the policy
    /// is refused, nothing is taken.
    @discardableResult
    mutating func take(_ action: ReviewAction, for items: [ReviewItemID]? = nil) throws -> [ReviewedItem] {
        let proposal = try propose(action, for: items)
        try policy.store(proposal.policy, compiler: KnowledgeBaseFixture.compiler(Self.services))
        made += 1
        return queue.accept(proposal)
    }

    /// Whether there is an action to undo.
    var canUndo: Bool {
        queue.proposeUndo(in: policy, live: live) != nil
    }

    /// Undoes the last action. A failure if there is none.
    mutating func undo() throws {
        let proposal = try #require(queue.proposeUndo(in: policy, live: live))
        try policy.store(proposal.policy, compiler: KnowledgeBaseFixture.compiler(Self.services))
        queue.accept(proposal)
    }

    /// The verdict the compiled policy gives a flow of the example agent now, with the score left out.
    func verdict(
        _ host: String,
        session: SessionRoot = Holder.root(),
        suffixes: PublicSuffixList = TableFixture.suffixes
    ) throws -> Verdict {
        let sessions = [Holder.root(), Holder.root(1), Holder.root(2)].map(self.session)
        // The reference makes each grant again for an actor, which a grant of the session kind refuses. The kind
        // decides no verdict: the subject and the times do.
        var policy = policy
        policy.grants = try policy.grants.map { grant in
            try Grant(
                id: grant.id, subject: grant.subject, destination: grant.destination, kind: .untilTime,
                issued: grant.issued, expires: grant.expires
            )
        }
        let table = try KnowledgeBaseFixture.compiler(Self.services, suffixes: suffixes)
            .compile(policy, generation: 1, sessions: sessions)
        return TableReference(table).verdict(.init(
            actor: Fixture.agentActor,
            session: session,
            destination: Fixture.named(host),
            now: flows.clock.now.wall
        ))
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
