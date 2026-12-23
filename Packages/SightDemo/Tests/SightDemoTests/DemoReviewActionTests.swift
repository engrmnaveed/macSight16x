// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightNet
import SightPolicy
import Testing

/// Every action on the sample queue and its Undo, taken on the sample policy at 10:02 in the order the app must keep
/// (policy-engine §9): worked out, admitted, compiled, then accepted.
struct DemoReviewActionTests {
    static let hour: Int64 = 60 * 60 * PolicyTime.microsecondsPerSecond

    /// The entries and the grants' destinations the queue's three things are named by.
    static func telemetry() throws -> ScopeEntry {
        try ScopeEntry(.service(ServiceKey("toolchain-telemetry")))
    }

    static func held() throws -> ScopeEntry {
        try ScopeEntry(.host(DomainName(SampleDayReview.held)))
    }

    static let hosts = [SampleDayReview.telemetry, SampleDayReview.held]

    // MARK: - Each action

    /// "Add both to scope": both join May reach in Claude Code's scope for acme-api, and no other scope changes. The
    /// telemetry was reached and the held place never was, so the scope then reads 12 services allowed, where it read
    /// 11.
    @Test func `with Add both to scope Claude Code may reach both from now on`() throws {
        var desk = try ReviewDesk()
        let before = desk.policy
        let scope = try SampleDayReview.scope(of: "Claude Code", in: before)
        #expect(desk.demo.servicesAllowed(by: scope, before: Day.now) == 11)
        #expect(try Self.hosts.map { try desk.isInScope(of: "Claude Code", $0) } == [false, false])

        try desk.take(.addToScope, on: #require(desk.cards.first).lines)
        let after = try SampleDayReview.scope(of: "Claude Code", in: desk.policy)
        #expect(try Set(after.mayReach) == Set(scope.mayReach).union([Self.telemetry(), Self.held()]))
        #expect(after.mayReach.count == scope.mayReach.count + 2)
        #expect(try Self.hosts.map { try desk.isInScope(of: "Claude Code", $0) } == [true, true])
        #expect(desk.demo.servicesAllowed(by: after, before: Day.now) == 12)

        #expect(desk.policy.scopes.filter { $0.id != scope.id } == before.scopes.filter { $0.id != scope.id })
        #expect(desk.policy.grants.isEmpty)
        #expect(desk.cards.map(\.actor?.agent?.rawValue) == ["codex"])
    }

    /// "Allow for this session": a grant for each host, for the session that runs in acme-api and no other.
    @Test func `with Allow for this session Claude Code's session gets a grant for each host`() throws {
        var desk = try ReviewDesk()
        let scopes = desk.policy.scopes
        try desk.take(.allowForSession, on: #require(desk.cards.first).lines)
        #expect(desk.policy.scopes == scopes)
        let grants = desk.policy.grants
        #expect(grants.allSatisfy { $0.kind == .session })
        #expect(try Set(grants.map(\.destination)) == Set(Self.hosts.map { try .host(DomainName($0)) }))
        #expect(grants.count == 2)
        let session = try #require(desk.review.sessions(at: Day.now).first { $0.root.agent.rawValue == "claude-code" })
        #expect(try grants.allSatisfy { try $0.subject == .session(root: session.root) })
        #expect(desk.queue.items.count == 1)
    }

    /// The hour is the actor's, so Codex can have one though yesterday's session has ended.
    @Test func `with Allow for one hour each agent gets an hour`() throws {
        var desk = try ReviewDesk()
        try desk.take(.allowForOneHour)
        let now = DemoReview.moment(Day.now).wall
        let grants = desk.policy.grants
        #expect(grants.allSatisfy { $0.kind == .untilTime && $0.issued == now })
        #expect(grants.allSatisfy { $0.expires == now.adding(microseconds: Self.hour) })
        let claudeCode = try GrantSubject.actor(.agent(key: AgentKey(rawValue: "claude-code")))
        let codex = try GrantSubject.actor(.agent(key: AgentKey(rawValue: "codex")))
        #expect(grants.count { $0.subject == claudeCode } == 2)
        #expect(grants.filter { $0.subject == codex }.map(\.destination) == [.address(SampleDayReview.stopped)])
        #expect(desk.queue.items.isEmpty)
    }

    /// "Stop these": both join Never in the same scope, whatever its other lists say.
    @Test func `with Stop these both join Claude Code's Never list`() throws {
        var desk = try ReviewDesk()
        let scope = try SampleDayReview.scope(of: "Claude Code", in: desk.policy)
        let change = try desk.take(.stop, on: #require(desk.cards.first).lines)
        let after = try SampleDayReview.scope(of: "Claude Code", in: desk.policy)
        #expect(try Set(after.never) == [Self.telemetry(), Self.held()])
        #expect(after.mayReach == scope.mayReach)
        #expect(change.ends.isEmpty)
        #expect(desk.demo.servicesAllowed(by: after, before: Day.now) == 11)
        #expect(desk.queue.items.count == 1)
    }

    /// Codex's card at B14: "Add to scope" lets it reach the address, and stopping it is a Never entry of its own.
    @Test func `an action on Codex's card changes Codex's scope and no other`() throws {
        let entry = ScopeEntry(.address(SampleDayReview.stopped))
        for action in [ReviewAction.addToScope, .stop] {
            var desk = try ReviewDesk()
            let before = desk.policy
            let scope = try SampleDayReview.scope(of: "Codex", in: before)
            try desk.take(action, on: #require(desk.cards.last).lines)
            let after = try SampleDayReview.scope(of: "Codex", in: desk.policy)
            #expect(after.mayReach == scope.mayReach + (action == .addToScope ? [entry] : []))
            #expect(after.never == (action == .stop ? [entry] : []))
            #expect(after.onNew == .stop)
            #expect(desk.policy.scopes.filter { $0.id != scope.id } == before.scopes.filter { $0.id != scope.id })
            #expect(desk.cards.map(\.actor?.agent?.rawValue) == ["claude-code"])
        }
    }

    @Test func `nothing is allowed for Codex's session, since it has ended`() throws {
        var desk = try ReviewDesk()
        let lines = try #require(desk.cards.last).lines
        #expect(throws: ReviewRefusal.notOffered) { try desk.take(.allowForSession, on: lines) }
        #expect(desk.queue.items.count == 3)
        #expect(desk.policy == desk.demo.admitted.policy)
    }

    /// The person kept the held upload stopped, so its retries are stopped until they allow that host in review.
    @Test(arguments: [ReviewAction.addToScope, .allowForSession, .allowForOneHour, .stop])
    func `allowing the held place ends what Keep stopped remembers of it`(_ action: ReviewAction) throws {
        var desk = try ReviewDesk()
        let retry = try DemoHoldTests.prompt(desk.review).first
        let decision = try Self.byGrant(retry.key, desk)
        #expect(decision.verdict == .pass && decision.reason == .grant)
        let later = HeldFlow(
            flow: ConnectionID(rawValue: UUID()), key: retry.key, process: retry.process, isOtherAccount: false,
            isBrowser: false, reason: decision.reason, rule: nil, amount: .atStart, paused: DemoReview.moment(Day.now)
        )
        #expect(desk.holds.keptStop(letThrough: later, by: decision) != nil)
        try desk.take(action)
        #expect((desk.holds.keptStop(letThrough: later, by: decision) == nil) == (action != .stop))
    }

    /// The decision on a flow to the held host once the agent has a grant for it.
    static func byGrant(_ key: FlowKey, _ desk: ReviewDesk) throws -> Decision {
        let table = try desk.review.compiler.compile(
            desk.admitted, generation: 1, sessions: desk.review.sessions(at: Day.now)
        )
        let now = DemoReview.moment(Day.now).wall
        let grant = try Grant(
            id: GrantID(rawValue: UUID()), subject: .actor(.agent(key: AgentKey(rawValue: "claude-code"))),
            destination: .host(DomainName(SampleDayReview.held)), kind: .untilTime, issued: now,
            expires: now.adding(microseconds: hour)
        )
        let facts = SignalFacts(
            sentBytes: .known(0), localDevicesInLastMinute: .known(0), screenIsLocked: .unknown(.notReported),
            idleTime: .unknown(.notReported)
        )
        let moment = EvaluationMoment(time: now, waitingGrants: [grant])
        return PolicyEvaluator(table).evaluate(key, facts: facts, at: moment).decision
    }

    // MARK: - Undo

    /// Which of the queue's lines an action is taken on.
    enum Chosen: CaseIterable {
        case everything, claudeCode, codex, telemetry, held

        func lines(_ cards: [ReviewCard]) -> [ReviewLine] {
            switch self {
            case .everything: cards.flatMap(\.lines)
            case .claudeCode: cards[0].lines
            case .codex: cards[1].lines
            case .telemetry: [cards[0].lines[1]]
            case .held: [cards[0].lines[0]]
            }
        }
    }

    /// Whatever was done, to one line, to a card or to all, Undo gives back the policy, the items and the cards as they
    /// were. Only the policy's generation goes on, since each is a later version.
    @Test(arguments: ReviewAction.allCases, Chosen.allCases)
    func `every action is taken back by Undo, wherever it was taken`(_ action: ReviewAction, _ chosen: Chosen) throws {
        var desk = try ReviewDesk()
        let (policy, items, cards) = (desk.policy, desk.queue.items, desk.cards)
        let lines = chosen.lines(cards)
        guard lines.contains(where: { $0.offers.contains(action) }) else {
            #expect(action == .allowForSession && chosen == .codex)
            return
        }
        try desk.take(action, on: lines)
        let decided = lines.filter { $0.offers.contains(action) }.count
        #expect(desk.queue.items.count == items.count - decided)
        #expect(desk.policy != policy)
        #expect(desk.queue.lastDecided.count == decided)

        try desk.undo()
        #expect(desk.queue.items == items)
        #expect(desk.queue.proposeUndo(desk.context) == nil)
        #expect(desk.policy.generation == policy.generation + 2)
        var undone = desk.policy
        undone.generation = policy.generation
        #expect(undone == policy)
        #expect(desk.cards == cards)
    }

    /// One after another, on the two cards, and back again in turn.
    @Test func `two actions are undone the last one first`() throws {
        var desk = try ReviewDesk()
        let cards = desk.cards
        try desk.take(.addToScope, on: cards[0].lines)
        let between = desk.policy
        try desk.take(.stop, on: cards[1].lines)
        #expect(desk.cards.isEmpty)
        try desk.undo()
        #expect(desk.policy.scopes == between.scopes)
        #expect(desk.cards == [cards[1]])
        try desk.undo()
        #expect(desk.policy.scopes == desk.demo.admitted.policy.scopes)
        #expect(desk.cards == cards)
    }
}
