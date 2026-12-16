// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The rules for a stream whose observing stopped (`SessionEvent.notObserving`), and for a chain, each with a stream
/// that keeps it and a stream that breaks it once.
@Suite("Session stream audit: observing stopped, and chains")
struct SessionStreamAuditObservingTests {
    typealias Fixture = SeamFixture

    static let session = Fixture.session(100)

    /// A session, then observing stops at 2; it resumes at 9, from 2.
    static let kept: [SessionEvent] = [
        .opened(session, at: Fixture.at(0)),
        .resynchronized,
        .changed(Fixture.joined(session), at: Fixture.at(2)),
        .notObserving(since: Fixture.at(2)),
        .gap(Fixture.gap(2, 9)),
        .ended(Fixture.ended(Fixture.joined(session), lastSeen: 2, foundGone: 9), at: Fixture.at(9)),
    ]

    @Test func `observing that stops and resumes with a gap from its last moment passes`() {
        #expect(SessionStreamAudit.rules(in: Self.kept).isEmpty)
        // A late reader's opening, then the news that observing has stopped.
        let late: [SessionEvent] = [
            .opened(Self.session, at: Fixture.at(2)), .resynchronized, .notObserving(since: Fixture.at(2)),
            .gap(Fixture.gap(2, 9, .subscriberFellBehind)), .opened(Self.session, at: Fixture.at(9)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: late).isEmpty)
    }

    @Test func `no session event while not observing`() {
        for event: SessionEvent in [
            .opened(Fixture.session(101), at: Fixture.at(3)),
            .changed(Fixture.joined(Self.session), at: Fixture.at(3)),
            .ended(Fixture.ended(Self.session, lastSeen: 2, foundGone: 3), at: Fixture.at(3)),
        ] {
            let stream: [SessionEvent] = [
                .opened(Self.session, at: Fixture.at(0)), .resynchronized, .notObserving(since: Fixture.at(2)), event,
            ]
            #expect(SessionStreamAudit.rules(in: stream) == [.eventWhileNotObserving])
        }
    }

    @Test func `never two in a row without the gap that ends the first`() {
        let twice: [SessionEvent] = [
            .resynchronized, .notObserving(since: Fixture.at(2)), .notObserving(since: Fixture.at(2)),
        ]
        #expect(SessionStreamAudit.rules(in: twice) == [.notObservingTwice])
        let again: [SessionEvent] = [
            .resynchronized, .notObserving(since: Fixture.at(2)), .gap(Fixture.gap(2, 9)),
            .notObserving(since: Fixture.at(9)),
        ]
        #expect(SessionStreamAudit.rules(in: again).isEmpty)
    }

    @Test func `the gap that ends it starts at the last moment observed`() {
        let later: [SessionEvent] = [.resynchronized, .notObserving(since: Fixture.at(2)), .gap(Fixture.gap(4, 9))]
        #expect(SessionStreamAudit.rules(in: later) == [.gapNotFromLastObserved])
    }

    @Test func `it comes after a run's marker, never inside the run`() {
        let inside: [SessionEvent] = [.notObserving(since: Fixture.at(0)), .resynchronized]
        #expect(SessionStreamAudit.rules(in: inside) == [.brokenResync(.notObservingInRun)])
    }

    @Test func `its moment is no earlier than one the stream reported`() {
        let back: [SessionEvent] = [
            .opened(Self.session, at: Fixture.at(5)), .resynchronized, .notObserving(since: Fixture.at(4)),
        ]
        #expect(SessionStreamAudit.rules(in: back) == [.timeWentBack(.eventBeforeEarlierEvent)])
    }

    @Test func `a chain never reads complete again, and never loses the sessions it lists`() {
        let inner = Fixture.session(101, inside: [Fixture.root(100)])
        var doubted = inner
        doubted.chain.isComplete = false
        var emptied = Fixture.joined(inner)
        emptied.chain.sessions = []
        let regained: [SessionEvent] = [
            .resynchronized, .opened(doubted, at: Fixture.at(0)), .changed(Fixture.joined(inner), at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: regained) == [.firstSightChanged])
        let lost: [SessionEvent] = [
            .resynchronized, .opened(inner, at: Fixture.at(0)), .changed(emptied, at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: lost) == [.firstSightChanged])
        // Doubt that comes is no breach.
        let doubting: [SessionEvent] = [
            .resynchronized, .opened(inner, at: Fixture.at(0)), .changed(doubted, at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: doubting).isEmpty)
    }
}
