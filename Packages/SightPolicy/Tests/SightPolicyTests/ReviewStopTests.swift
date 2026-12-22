// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Grants are read before scopes, so a Never entry alone would not stop what one lets through. Stop therefore ends
/// the grants that hold where its entry applies, and no other (policy-engine §9).
@Suite("Stop and the grants it ends")
struct ReviewStopTests {
    static let place = Grant.Destination.host(Fixture.domain("a.example"))
    static let elsewhere = ProjectID(rawValue: Fixture.id(0xA2))

    /// A grant that stands now.
    static func grant(
        _ id: Int,
        _ subject: Grant.Subject,
        _ destination: Grant.Destination = place
    ) throws -> Grant {
        let now = ManualClock().now.wall
        return try Grant(
            id: GrantID(rawValue: Fixture.id(id)), subject: subject, destination: destination, kind: .untilTime,
            issued: now, expires: now.adding(microseconds: 1000)
        )
    }

    /// Checks what flows to the host get in the example agent's sessions with these pids.
    static func expect(_ verdicts: [Int32: Verdict], _ bench: ReviewBench) throws {
        for (pid, verdict) in verdicts {
            #expect(try bench.verdict("a.example", session: Holder.root(pid)) == verdict, "\(pid)")
        }
    }

    @Test func `it ends every grant that lets the actor reach the place in that project`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        let kept = try [
            Self.grant(1, .session(root: Holder.root()), .host(Fixture.domain("b.example"))),
            Self.grant(2, .session(root: Holder.root(1, agent: Fixture.otherAgent))),
            Self.grant(3, .actor(Fixture.otherAgentActor)),
        ]
        bench.live.insert(Holder.root(1, agent: Fixture.otherAgent))
        bench.policy.grants = try [
            Self.grant(4, .actor(Fixture.agentActor)),
            kept[0],
            Self.grant(5, .session(root: Holder.root())),
            // Another session of the agent in the project.
            Self.grant(6, .session(root: Holder.root(1))),
            kept[1],
            // The address the host was at.
            Self.grant(7, .session(root: Holder.root()), .address(Fixture.documentationAddress)),
            kept[2],
        ]
        try Self.expect([4242: .pass, 1: .pass], bench)
        try bench.take(.stop)
        try Self.expect([4242: .stop, 1: .stop], bench)
        #expect(bench.policy.grants == kept)
    }

    /// The person gave it to that session, and the entry does not reach there.
    @Test func `a grant for a session in another project stays, and still lets it through`() throws {
        var bench = ReviewBench(scopes: [ReviewActionTests.scope()])
        bench.projects = [Holder.root(1): .known(Self.elsewhere), Holder.root(2): .unknown(.notReported)]
        try bench.note("a.example")
        let kept = try [
            Self.grant(1, .session(root: Holder.root(1))), Self.grant(2, .session(root: Holder.root(2))),
        ]
        bench.policy.grants = try kept + [Self.grant(3, .session(root: Holder.root()))]
        try bench.take(.stop)
        #expect(bench.policy.grants == kept)
        try Self.expect([4242: .stop, 1: .pass, 2: .pass], bench)
    }

    /// A session whose project is not known is judged by the agent's default scope, so the entry goes there, and
    /// reaches every project with no scope of its own.
    @Test func `stop in the default scope ends grants wherever that scope is the one in effect`() throws {
        var bench = ReviewBench(scopes: [
            ReviewActionTests.scope(1), ReviewActionTests.scope(2, project: Self.elsewhere),
        ])
        bench.projects = [Holder.root(): .unknown(.notReported), Holder.root(1): .known(Self.elsewhere)]
        try bench.note("a.example", by: Holder.session(project: .unknown(.notReported)))
        let own = try Self.grant(1, .session(root: Holder.root(1)))
        bench.policy.grants = try [own, Self.grant(2, .session(root: Holder.root(2)))]
        try bench.take(.stop)
        #expect(bench.policy.scopes.map(\.never.count) == [1, 0])
        #expect(bench.policy.grants == [own])
        try Self.expect([4242: .stop, 1: .pass, 2: .stop], bench)
    }

    /// The agent's hour holds in every project, this one too, so it could not stay and the entry still stop.
    @Test func `an hour given to the whole agent ends, whichever project the stop is for`() throws {
        var bench = ReviewBench(scopes: [ReviewActionTests.scope()])
        bench.projects = [Holder.root(1): .known(Self.elsewhere)]
        try bench.note("a.example")
        bench.policy.grants = try [Self.grant(1, .actor(Fixture.agentActor))]
        try bench.take(.stop)
        #expect(bench.policy.grants.isEmpty)
        try Self.expect([4242: .stop, 1: .note], bench)
    }

    @Test func `for an app it ends the app's own grants`() throws {
        var bench = ReviewBench()
        try bench.note("a.example", by: Holder.signedApp)
        let other = try AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.app1")
        let kept = try [
            Self.grant(1, .actor(.app(signature: other))), Self.grant(2, .session(root: Holder.root())),
        ]
        bench.policy.grants = try kept + [Self.grant(3, .actor(.app(signature: Holder.app)))]
        try bench.take(.stop)
        #expect(bench.policy.grants == kept)
    }

    @Test func `on a service it ends the grants for the service's own hosts`() throws {
        var bench = try ReviewBench.withServices()
        try bench.note("packages.example")
        let shared = try Self.grant(
            1, .session(root: Holder.root()), .host(Fixture.domain("packages-pages.example"))
        )
        bench.policy.grants = try [
            shared,
            Self.grant(2, .session(root: Holder.root()), .host(Fixture.domain("packages.example"))),
            Self.grant(3, .session(root: Holder.root()), .host(Fixture.domain("packages-files.example"))),
        ]
        try bench.take(.stop)
        // The entry does not cover a domain that many customers share, so a grant for one stays.
        #expect(bench.policy.grants == [shared])
        #expect(try bench.verdict("packages-files.example") == .stop)
    }

    /// The entry was there already, so nothing changes but the grants.
    @Test func `a grant given over a Never entry ends when the person stops the place again`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        try bench.take(.stop)
        let scopes = bench.policy.scopes
        bench.policy.grants = try [Self.grant(1, .session(root: Holder.root()))]
        try Self.expect([4242: .pass], bench)
        try bench.note("a.example")
        try bench.take(.stop)
        #expect(bench.policy.scopes == scopes)
        #expect(bench.policy.grants.isEmpty)
        try bench.undo()
        #expect(bench.policy.grants.count == 1)
    }
}
