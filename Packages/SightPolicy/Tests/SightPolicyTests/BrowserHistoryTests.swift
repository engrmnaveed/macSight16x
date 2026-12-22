// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A browser's history is kept nowhere (decision #98), so for its own flows nothing about newness is scored or said.
/// Only `FlowKey.historyIsNotKept` says so, and only of an app with a signature.
@Suite("A browser's history")
struct BrowserHistoryTests {
    typealias Case = SignalCase

    static func signals(
        _ destination: FlowDestination,
        from actor: FlowActor,
        isNotKept: Bool,
        facts: SignalFacts = Case.quiet,
        in table: DecisionTable = Case.table()
    ) -> FlowSignals {
        PolicyEvaluator(table).signals(
            for: Case.flow(destination, from: actor, historyIsNotKept: isNotKept),
            facts: facts
        )
    }

    @Test func `newness is not scored for a browser with a scope, on any visit`() {
        let first = Self.signals(Fixture.named("else.example"), from: Case.app, isNotKept: true)
        #expect(first.newForActor == .notKnown && first.newForMac == .notKnown)
        #expect(first.kinds == [.notRecognized])
        #expect(Self.signals(Fixture.named("docs.example"), from: Case.app, isNotKept: true).kinds == [])
        // The same app, not known to be a browser, has its history read and scored.
        let app = Self.signals(Fixture.named("else.example"), from: Case.app, isNotKept: false)
        #expect(app.newForActor == .new && app.newForMac == .new)
        // Records left from before it was known to be a browser are not read either.
        let table = Case.table(app: [Case.name("else.example")], mac: [Case.name("else.example")])
        let known = Self.signals(Fixture.named("else.example"), from: Case.app, isNotKept: true, in: table)
        #expect(known.newForActor == .notKnown && known.newForMac == .notKnown)
    }

    @Test func `a browser's upload counts over the size limit alone`() {
        let table = Case.table(usual: [TableFixture.appActor: 1000])
        func upload(_ bytes: UInt64, isNotKept: Bool) -> LargeUpload? {
            var facts = Case.quiet
            facts.sentBytes = .known(bytes)
            let destination = Fixture.named("else.example")
            return Self.signals(destination, from: Case.app, isNotKept: isNotKept, facts: facts, in: table).upload
        }
        #expect(upload(5001, isNotKept: false)?.isOverKnownUsual == true)
        #expect(upload(5001, isNotKept: true) == nil)
        #expect(upload(10_000_001, isNotKept: true)
            == LargeUpload(bytes: 10_000_001, isOverKnownUsual: false, isOverSizeLimit: true))
    }

    @Test func `the mark is read for nothing but an app with a signature`() {
        // An agent's session keeps its history, a browser it started included, and nobody gains by the mark.
        let actors: [FlowActor] = [
            Case.session(), Case.session(kind: .bot), .system(strength: .observed), .system(strength: .incomplete),
            .app(signature: nil), .possibleAgent(signature: nil), .program, .notKnown,
        ]
        for actor in actors {
            let marked = Self.signals(Fixture.named("else.example"), from: actor, isNotKept: true)
            let unmarked = Self.signals(Fixture.named("else.example"), from: actor, isNotKept: false)
            #expect(marked == unmarked && marked.newForMac == .new, "\(actor)")
        }
        let possible = FlowActor.possibleAgent(signature: TableFixture.app)
        #expect(Self.signals(Fixture.named("else.example"), from: possible, isNotKept: true).newForMac == .notKnown)
    }

    @Test func `the other signals count for a browser as for any app`() {
        var facts = Case.quiet
        facts.sentBytes = .known(10_000_001)
        facts.screenIsLocked = .known(true)
        let signals = Self.signals(
            Fixture.destination(address: Case.elsewhere, port: 8443),
            from: Case.app,
            isNotKept: true,
            facts: facts
        )
        #expect(signals.kinds == [.bareAddress, .notRecognized, .largeUpload, .unusualPort, .away])
    }
}
