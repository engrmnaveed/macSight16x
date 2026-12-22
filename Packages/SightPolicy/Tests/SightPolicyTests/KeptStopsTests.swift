// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Keep stopped covers the program's retries, until the session ends or for an hour (policy-engine §6).
@Suite("Kept stops")
struct KeptStopsTests {
    static let hour: Int64 = 3_600_000_000

    /// A bench on which the person kept `actor`'s flow stopped, and the hold they answered.
    static func kept(_ actor: FlowActor = Holder.session()) throws -> (HoldBench, HoldID) {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(actor))
        #expect(bench.answer(hold, .keepStopped).result == .taken)
        return (bench, hold)
    }

    @Test func `a retry after Keep stopped is stopped at once and named after the hold that was answered`() throws {
        var (bench, hold) = try Self.kept()
        bench.clock.advance(seconds: 90)
        let retry = bench.flow()
        let admission = bench.hold(retry)
        #expect(admission.keptStop == KeptStop(hold: hold, flow: retry.flow, stopped: bench.clock.now))
        #expect(admission.ends.isEmpty)
        #expect(bench.queue.prompt == nil)
    }

    static let withoutSession: [FlowActor] = [
        .app(signature: Holder.app), .possibleAgent(signature: Holder.app), .system(strength: .observed), .program,
    ]

    @Test(arguments: withoutSession)
    func `for a program with no session it lasts one hour from the answer`(_ actor: FlowActor) throws {
        var (bench, hold) = try Self.kept(actor)
        bench.clock.setWall(bySeconds: 7200)
        bench.clock.advance(microseconds: Self.hour - 1)
        #expect(bench.hold(bench.flow(actor)).keptStop?.hold == hold)
        bench.clock.advance(microseconds: 1)
        #expect(bench.hold(bench.flow(actor)).request != nil)
        #expect(bench.queue.keptStopCount == 0)
    }

    @Test func `for a session it lasts until that session ends`() throws {
        var (bench, hold) = try Self.kept()
        bench.clock.advance(microseconds: 30 * Self.hour)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
        bench.queue.sessionEnded(Holder.root(1))
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
        bench.queue.sessionEnded(Holder.root())
        #expect(bench.hold(bench.flow()).request != nil)
    }

    @Test func `it covers the same session, account and destination only`() throws {
        var (bench, _) = try Self.kept()
        let others = [
            bench.flow(Holder.session(1)), bench.flow(to: Fixture.named("other.example")),
            bench.flow(to: Fixture.named("a.drop.example")), bench.flow(isOtherAccount: true),
            bench.flow(.app(signature: Holder.app)),
        ]
        for other in others {
            #expect(bench.hold(other).request != nil)
        }
    }

    @Test func `it covers every session whose hold was on the prompt`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow(Holder.session(1)))
        let second = try bench.wait(bench.flow(Holder.session(2)))
        bench.answer(first, .keepStopped)
        #expect(bench.hold(bench.flow(Holder.session(1))).keptStop?.hold == first)
        #expect(bench.hold(bench.flow(Holder.session(2))).keptStop?.hold == second)
    }

    @Test func `no other ending is remembered, a timeout least of all`() throws {
        let endings: [(String, @Sendable (inout HoldBench, HoldID) throws -> Void)] = [
            ("timeout", { bench, _ in bench.clock.advance(seconds: 30) }),
            ("allow once", { bench, hold in bench.answer(hold, .allowOnce) }),
            ("session", { bench, hold in try bench.answer(hold, .allowForSession(bench.grant())) }),
            ("scope", { bench, hold in bench.answer(hold, .addToScope) }),
            ("pause", { bench, _ in _ = bench.queue.pause(nil, at: bench.clock.now) }),
            ("no app", { bench, _ in
                _ = bench.queue.setApp(connected: false, at: bench.clock.now)
                _ = bench.queue.setApp(connected: true, at: bench.clock.now)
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
        var (bench, hold) = try Self.kept()
        _ = bench.queue.pause(Fixture.agentActor, at: bench.clock.now)
        _ = bench.queue.pause(nil, at: bench.clock.now)
        bench.clock.advance(seconds: 60)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
    }

    @Test func `it stands with no app connected, where the default would let an app pass`() throws {
        var (bench, hold) = try Self.kept(.app(signature: Holder.app))
        _ = bench.queue.setApp(connected: false, at: bench.clock.now)
        #expect(bench.hold(bench.flow(.app(signature: Holder.app))).keptStop?.hold == hold)
    }

    // MARK: A retry the evaluator lets through

    /// Why a flow goes through when only the score or a setting lets it.
    static let notThePersonsWord: Set<ReasonCode> = [.scored, .noScope, .inScopeNew, .onNewFloor, .outerSession]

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

    // MARK: The other choice, taken in review

    static let host = Grant.Destination.host(Fixture.domain("drop.example"))

    static func addition(
        _ list: ScopeList = .mayReach,
        project: ProjectID? = Fixture.project,
        host: String = "drop.example"
    ) -> PolicyChange {
        .addition(ScopeAddition(
            owner: Fixture.agentActor, project: project, list: list, entry: ScopeEntry(.host(Fixture.domain(host))),
            newScope: ScopeID(rawValue: Fixture.id(1)), startingFrom: .codingAgent
        ))
    }

    static func grant(_ subject: Grant.Subject, _ destination: Grant.Destination = host) -> PolicyChange {
        let now = ManualClock().now.wall
        return .grant(try! Grant(
            id: GrantID(rawValue: Fixture.id(1)), subject: subject, destination: destination, kind: .untilTime,
            issued: now, expires: now.adding(microseconds: hour)
        ))
    }

    /// Changes that let the kept session reach the kept host: a grant for the session or its agent, a May reach entry.
    static let allowing: [PolicyChange] = [
        grant(try! .session(root: Holder.root())), grant(.actor(Fixture.agentActor)), addition(),
    ]

    /// Changes for another session, agent, host or project, and entries that allow nothing.
    static let other: [PolicyChange] = [
        grant(try! .session(root: Holder.root(1))), grant(.actor(Fixture.otherAgentActor)),
        grant(.actor(Fixture.agentActor), .host(Fixture.domain("other.example"))),
        addition(host: "other.example"), addition(project: nil), addition(.never), addition(.alwaysAsk),
    ]

    @Test(arguments: allowing)
    func `the other choice taken in review ends it at once`(_ change: PolicyChange) throws {
        var (bench, _) = try Self.kept()
        bench.queue.allow(change)
        #expect(bench.hold(bench.flow()).request != nil)
        #expect(bench.queue.keptStopCount == 0)
    }

    @Test(arguments: other)
    func `a change that does not allow that program that destination leaves it`(_ change: PolicyChange) throws {
        var (bench, hold) = try Self.kept()
        bench.queue.allow(change)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
    }

    /// Its review item knows the address alone, so that is what a choice there allows.
    @Test(arguments: [host, .address(Fixture.documentationAddress)])
    func `for another account, allowing the host or its address ends it`(_ allowed: Grant.Destination) throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(isOtherAccount: true))
        bench.answer(hold, .keepStopped)
        #expect(bench.hold(bench.flow(isOtherAccount: true)).keptStop?.hold == hold)
        bench.queue.allow(Self.grant(.actor(Fixture.agentActor), allowed))
        #expect(bench.hold(bench.flow(isOtherAccount: true)).request != nil)
    }

    @Test func `add to scope for another session of the project ends it too`() throws {
        var (bench, _) = try Self.kept(Holder.session(1))
        let other = try bench.wait(bench.flow(Holder.session(2)))
        #expect(bench.answer(other, .addToScope).result == .taken)
        #expect(bench.hold(bench.flow(Holder.session(1))).request != nil)
    }

    // MARK: Bounds

    @Test func `past 256 answers the oldest is forgotten, and asked about again`() throws {
        var bench = HoldBench()
        for index in 0 ... KeptStops.most {
            let hold = try bench.wait(bench.flow(to: Fixture.named("h\(index).example")))
            bench.answer(hold, .keepStopped)
        }
        #expect(KeptStops.most == 256)
        #expect(bench.queue.keptStopCount == KeptStops.most)
        #expect(bench.hold(bench.flow(to: Fixture.named("h1.example"))).keptStop != nil)
        #expect(bench.hold(bench.flow(to: Fixture.named("h0.example"))).request != nil)
    }

    @Test func `a flow nothing could repeat is not remembered`() throws {
        for (actor, destination, process) in [
            (FlowActor.program, Fixture.named("drop.example"), Observed<ProcessKey>.unknown(.notReported)),
            (Holder.session(), Fixture.destination(address: nil), .known(Holder.process(1))),
        ] {
            var bench = HoldBench()
            let hold = try bench.wait(bench.flow(actor, to: destination, process: process))
            #expect(bench.answer(hold, .keepStopped).result == .taken)
            #expect(bench.queue.keptStopCount == 0)
        }
    }
}
