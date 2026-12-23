// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What makes and ends the memory of Keep stopped: only the person's answers, each for its own destination
/// (policy-engine §6).
@Suite("Kept stops: what makes and ends them")
struct KeptStopsEndTests {
    static let otherProject = ProjectID(rawValue: Fixture.id(0xA2))

    @Test func `no other ending is remembered, a timeout least of all`() throws {
        let endings: [(String, @Sendable (inout HoldBench, HoldID) throws -> Void)] = [
            ("timeout", { bench, _ in bench.clock.advance(seconds: 30) }),
            ("allow once", { bench, hold in bench.allowOnce(all: hold) }),
            ("session", { bench, hold in try bench.answer(hold, .allowForSession(bench.grant())) }),
            ("scope", { bench, hold in bench.answer(hold, .addToScope) }),
            ("pause", { bench, _ in _ = bench.queue.pause(nil, at: bench.clock.now) }),
            ("no app", { bench, _ in
                bench.setSight(.noApp)
                bench.setSight(.inSight)
            }),
            ("out of sight", { bench, _ in
                bench.setSight(.outOfSight)
                bench.clock.advance(seconds: 60)
                bench.setSight(.inSight)
            }),
        ]
        for (what, end) in endings {
            var bench = HoldBench()
            let hold = try bench.wait(bench.flow())
            try end(&bench, hold)
            #expect(bench.hold(bench.flow()).request != nil, "\(what)")
            #expect(bench.queue.keptStopCount == 0, "\(what)")
        }
    }

    @Test func `a pause and its end leave it as it is`() throws {
        var (bench, hold) = try KeptStopsTests.kept()
        _ = bench.queue.pause(Fixture.agentActor, at: bench.clock.now)
        _ = bench.queue.pause(nil, at: bench.clock.now)
        bench.clock.advance(seconds: 60)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
    }

    // MARK: A retry the evaluator lets through

    /// Why a flow goes through when nothing the person said is about this destination. A grant for it ended the memory
    /// when it was given, so one that lets a retry through here is for another.
    static let notThePersonsWord: Set<ReasonCode> = [
        .scored, .noScope, .inScopeNew, .onNewFloor, .outerSession, .grant, .destinationNotKnown,
    ]

    @Test(arguments: ReasonCode.allCases)
    func `an upload kept stopped cannot start again, unless the person let it`(_ reason: ReasonCode) throws {
        var bench = HoldBench()
        #expect(bench.queue.keptStop(letThrough: bench.flow(reason: reason)) == nil)
        let upload = bench.flow(amount: .midFlow(alreadySent: 10_000_000, attempted: .known(400_000)))
        let hold = try bench.wait(upload)
        bench.answer(hold, .keepStopped)
        bench.clock.advance(seconds: 5)
        let retry = bench.flow(reason: reason)
        let stop = KeptStop(hold: hold, flow: retry.flow, stopped: bench.clock.now)
        let expected = Self.notThePersonsWord.contains(reason) ? stop : nil
        #expect(bench.queue.keptStop(letThrough: retry) == expected)
        let elsewhere = bench.flow(to: Fixture.named("other.example"), reason: reason)
        #expect(bench.queue.keptStop(letThrough: elsewhere) == nil)
        bench.queue.sessionEnded(Holder.root())
        #expect(bench.queue.keptStop(letThrough: retry) == nil)
    }

    // MARK: An answer for another destination

    @Test func `allowing an address leaves a host there kept stopped, and a grant for the one is none for the other`(
    ) throws {
        var (bench, kept) = try KeptStopsTests.kept()
        let bare = Fixture.at(Fixture.documentationAddress)
        let address = try bench.wait(bench.flow(to: bare))
        #expect(try bench.answer(address, .allowForSession(bench.grant())).result == .taken)
        #expect(bench.hold(bench.flow()).keptStop?.hold == kept)
        // The evaluator answers by the address too, so the retry is let through by that grant.
        #expect(bench.queue.keptStop(letThrough: bench.flow(reason: .grant))?.hold == kept)
        #expect(bench.queue.keptStop(letThrough: bench.flow(to: bare, reason: .grant)) == nil)
    }

    @Test func `allowing one port of this Mac leaves another kept stopped`() throws {
        var (bench, kept) = try KeptStopsTests.kept(to: Places.cache)
        let database = try bench.wait(bench.flow(to: Places.database))
        #expect(bench.answer(database, .addToScope).result == .taken)
        #expect(bench.hold(bench.flow(to: Places.cache)).keptStop?.hold == kept)
        #expect(bench.hold(bench.flow(to: Places.database)).request != nil)
    }

    @Test func `add to scope for another session of the project ends it too`() throws {
        var (bench, _) = try KeptStopsTests.kept(Holder.session(1))
        let other = try bench.wait(bench.flow(Holder.session(2)))
        #expect(bench.answer(other, .addToScope).result == .taken)
        #expect(bench.hold(bench.flow(Holder.session(1))).request != nil)
    }

    @Test(arguments: [
        Holder.session(2, agent: Fixture.otherAgent), Holder.session(2, project: .known(otherProject)),
        Holder.session(2, project: .unknown(.notReported)), Holder.signedApp,
    ])
    func `add to scope for another actor or project leaves it`(_ other: FlowActor) throws {
        var (bench, kept) = try KeptStopsTests.kept(Holder.session(1))
        let hold = try bench.wait(bench.flow(other))
        #expect(bench.answer(hold, .addToScope).result == .taken)
        #expect(bench.hold(bench.flow(Holder.session(1))).keptStop?.hold == kept)
    }

    // MARK: The other choice, taken in review

    static let host = Grant.Destination.host(Fixture.domain("drop.example"))

    static func addition(
        _ list: ScopeList = .mayReach,
        owner: ActorRef = Fixture.agentActor,
        project: ProjectID? = Fixture.project,
        entry: ScopeEntry = ScopeEntry(.host(Fixture.domain("drop.example")))
    ) -> PolicyChange {
        .addition(ScopeAddition(
            owner: owner, project: project, list: list, entry: entry,
            newScope: ScopeID(rawValue: Fixture.id(1)), startingFrom: .codingAgent
        ))
    }

    static func grant(_ subject: Grant.Subject, _ destination: Grant.Destination = host) -> PolicyChange {
        let now = ManualClock().now.wall
        return .grant(try! Grant(
            id: GrantID(rawValue: Fixture.id(1)), subject: subject, destination: destination, kind: .untilTime,
            issued: now, expires: now.adding(microseconds: KeptStopsTests.hour)
        ))
    }

    /// Changes that let the kept session reach the kept host: a grant for the session or its agent, a May reach entry.
    static let allowing: [PolicyChange] = [
        grant(try! .session(root: Holder.root())), grant(.actor(Fixture.agentActor)), addition(),
    ]

    /// Changes for another session, agent, destination or project, and entries that allow nothing.
    static let other: [PolicyChange] = [
        grant(try! .session(root: Holder.root(1))), grant(.actor(Fixture.otherAgentActor)),
        grant(.actor(Fixture.agentActor), .host(Fixture.domain("other.example"))),
        grant(.actor(Fixture.agentActor), .address(Fixture.documentationAddress)),
        addition(entry: ScopeEntry(.host(Fixture.domain("other.example")))),
        addition(entry: ScopeEntry(.address(Fixture.documentationAddress))),
        addition(owner: Fixture.otherAgentActor), addition(project: nil), addition(.never), addition(.alwaysAsk),
    ]

    @Test(arguments: allowing)
    func `the other choice taken in review ends it at once`(_ change: PolicyChange) throws {
        var (bench, _) = try KeptStopsTests.kept()
        bench.queue.allow(change)
        #expect(bench.hold(bench.flow()).request != nil)
        #expect(bench.queue.keptStopCount == 0)
    }

    @Test(arguments: other)
    func `a change that does not allow that program that destination leaves it`(_ change: PolicyChange) throws {
        var (bench, hold) = try KeptStopsTests.kept()
        bench.queue.allow(change)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
    }

    /// Such a host has no grant and no entry of its own, and what is allowed for its address is for the address.
    @Test func `nothing allowed for an address ends what was kept for a host the policy cannot name there`() throws {
        var (bench, hold) = try KeptStopsTests.kept(to: Places.unheld)
        let address = Fixture.documentationAddress
        bench.queue.allow(Self.grant(.actor(Fixture.agentActor), .address(address)))
        bench.queue.allow(Self.addition(entry: ScopeEntry(.address(address))))
        #expect(bench.hold(bench.flow(to: Places.unheld)).keptStop?.hold == hold)
    }
}
