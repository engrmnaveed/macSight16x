// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The session stream's contract (`SessionSource`), one rule a test: a stream that keeps it passes, and a stream that
/// breaks one rule once is caught with that rule.
@Suite("Session stream audit")
struct SessionStreamAuditTests {
    typealias Rule = SessionStreamAudit.Rule
    typealias Fixture = SeamFixture

    static let outer = Fixture.session(100)
    static let inner = Fixture.session(101, EngineRegistry.otherAgent, inside: [Fixture.root(100)], firstSeen: 1)

    /// An opening with the outer session, a live inner one, a change, a gap that starts no resync, and the end of both.
    static let kept: [SessionEvent] = [
        .opened(outer, at: Fixture.at(0)),
        .resynchronized,
        .opened(inner, at: Fixture.at(1)),
        .changed(Fixture.joined(inner), at: Fixture.at(2)),
        .gap(Fixture.gap(2, 5)),
        .ended(Fixture.ended(Fixture.joined(inner), lastSeen: 5, foundGone: 6), at: Fixture.at(6)),
        .ended(Fixture.ended(outer, lastSeen: 6, foundGone: 7), at: Fixture.at(7)),
    ]

    @Test func `a stream that keeps the contract passes, with a resync and one voided on the way`() {
        #expect(SessionStreamAudit.rules(in: Self.kept).isEmpty)
        let resynced: [SessionEvent] = [
            .opened(Self.outer, at: Fixture.at(0)),
            .opened(Self.inner, at: Fixture.at(0)),
            .resynchronized,
            .gap(Fixture.gap(0, 3, .subscriberFellBehind)),
            .opened(Self.outer, at: Fixture.at(3)),
            .gap(Fixture.gap(3, 4, .subscriberFellBehind)),
            .opened(Self.outer, at: Fixture.at(4)),
            .ended(Fixture.ended(Self.inner, lastSeen: 1, foundGone: 4), at: Fixture.at(4)),
            .opened(Fixture.session(102, firstSeen: 3), at: Fixture.at(4)),
            .resynchronized,
            .changed(Fixture.joined(Self.outer), at: Fixture.at(5)),
        ]
        #expect(SessionStreamAudit.rules(in: resynced).isEmpty)
    }

    @Test func `an opening may list a session whose life is over, and nothing comes for it after`() {
        let over = Fixture.ended(Self.outer, lastSeen: 0, foundGone: 0)
        #expect(SessionStreamAudit.rules(in: [.opened(over, at: Fixture.at(0)), .resynchronized]).isEmpty)
        let after: [SessionEvent] = [.opened(over, at: Fixture.at(0)), .resynchronized, .ended(over, at: Fixture.at(1))]
        #expect(SessionStreamAudit.rules(in: after) == [.afterEnd])
    }

    @Test func `a change or an end for a session never opened`() {
        #expect(SessionStreamAudit.rules(in: [.resynchronized, .changed(Self.outer, at: Fixture.at(0))]) == [
            .notOpened,
        ])
        let over = Fixture.ended(Self.outer, lastSeen: 0, foundGone: 1)
        #expect(SessionStreamAudit.rules(in: [.resynchronized, .ended(over, at: Fixture.at(1))]) == [.notOpened])
    }

    @Test func `a session ended twice`() {
        let over = Fixture.ended(Self.outer, lastSeen: 0, foundGone: 1)
        let twice: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)),
            .ended(over, at: Fixture.at(1)), .ended(over, at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: twice) == [.afterEnd])
    }

    @Test func `a session opened twice, live or in one run`() {
        let live: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .opened(Self.outer, at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: live) == [.openedTwice])
        let inRun: [SessionEvent] = [
            .opened(Self.outer, at: Fixture.at(0)), .opened(Self.outer, at: Fixture.at(0)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: inRun) == [.openedTwice])
    }

    @Test func `a session opened again after its end`() {
        let over = Fixture.ended(Self.outer, lastSeen: 0, foundGone: 1)
        let again: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)),
            .ended(over, at: Fixture.at(1)), .opened(Self.outer, at: Fixture.at(2)),
        ]
        #expect(SessionStreamAudit.rules(in: again) == [.afterEnd])
    }

    @Test func `a change sent when only time moved`() {
        let heartbeat: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .changed(Self.outer, at: Fixture.at(300)),
        ]
        #expect(SessionStreamAudit.rules(in: heartbeat) == [.heartbeat])
    }

    @Test func `a change that ends a session, an end of a session going on, a restatement of one that ended`() {
        let over = Fixture.ended(Self.outer, lastSeen: 0, foundGone: 1)
        let change: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .changed(over, at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: change) == [.lifeMismatch])
        let end: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .ended(
                Fixture.joined(Self.outer),
                at: Fixture.at(1)
            ),
        ]
        #expect(SessionStreamAudit.rules(in: end) == [.lifeMismatch])
        let restated: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)),
            .gap(Fixture.gap(0, 2, .subscriberFellBehind)), .opened(over, at: Fixture.at(2)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: restated) == [.lifeMismatch])
    }

    @Test func `a fact kept from the first report changed`() {
        let moved = Fixture.session(100, firstSeen: 5)
        let changed: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .changed(moved, at: Fixture.at(5)),
        ]
        #expect(SessionStreamAudit.rules(in: changed) == [.firstSightChanged])
    }

    @Test func `a host that exits, and one that had and runs again`() {
        var without = Self.outer
        without.hostHasExited = true
        let exits: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .changed(without, at: Fixture.at(5)),
        ]
        #expect(SessionStreamAudit.rules(in: exits).isEmpty)
        let runsAgain = exits + [.changed(Self.outer, at: Fixture.at(6))]
        #expect(SessionStreamAudit.rules(in: runsAgain) == [.firstSightChanged])
    }

    /// The program of a session before and after a change, and whether the contract has room for it.
    struct Programs {
        var before: EngineProgram
        var after: EngineProgram
        var isAllowed = false
    }

    static let programs = [
        Programs(before: EngineProgram.pathAgent.unread, after: .pathAgent, isAllowed: true),
        Programs(before: .pathAgent, after: EngineProgram.pathAgent.unread),
        Programs(before: .agent, after: .agentElsewhere),
        Programs(before: .agent, after: .atTheAgentsPath),
        Programs(before: EngineProgram.agent.unread, after: .agentElsewhere),
        Programs(before: .unreadable, after: .agent),
        Programs(
            before: .unreadable,
            after: EngineProgram(path: .unknown(.notReported), signing: EngineProgram.agent.signing)
        ),
        Programs(before: .agent, after: .unreadable),
    ]

    @Test(arguments: programs)
    func `the program a session was recognized by changed, or had its missing signature added`(row: Programs) {
        var before = Self.outer
        before.rootProgram = row.before.ofASession
        var after = Self.outer
        after.rootProgram = row.after.ofASession
        let events: [SessionEvent] = [
            .resynchronized, .opened(before, at: Fixture.at(0)), .changed(after, at: Fixture.at(1)),
        ]
        #expect(SessionStreamAudit.rules(in: events) == (row.isAllowed ? [] : [.firstSightChanged]))
    }

    @Test func `an inner session listed before its outer, in the opening and in a resync, and no breach live`() {
        let opening: [SessionEvent] = [
            .opened(Self.inner, at: Fixture.at(1)), .opened(Self.outer, at: Fixture.at(1)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: opening) == [.innerBeforeOuter])
        let resync: [SessionEvent] = [
            .opened(Self.outer, at: Fixture.at(1)), .opened(Self.inner, at: Fixture.at(1)), .resynchronized,
            .gap(Fixture.gap(1, 2, .subscriberFellBehind)),
            .opened(Self.inner, at: Fixture.at(2)), .opened(Self.outer, at: Fixture.at(2)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: resync) == [.innerBeforeOuter])
        // A session a walk named only as an outer one starts when an answer names it as a process's own: in a later
        // step of the seam, at a later time or at the same one.
        for second in [1.0, 2.0] {
            let live: [SessionEvent] = [
                .resynchronized, .opened(Self.inner, at: Fixture.at(1)), .opened(Self.outer, at: Fixture.at(second)),
            ]
            #expect(SessionStreamAudit.rules(in: live).isEmpty)
        }
    }

    @Test func `a restatement in a resync of what the reader held, outer first, is no breach`() {
        let held: [SessionEvent] = [
            .opened(Self.outer, at: Fixture.at(1)), .opened(Self.inner, at: Fixture.at(1)), .resynchronized,
            .gap(Fixture.gap(1, 2, .subscriberFellBehind)),
            .opened(Self.outer, at: Fixture.at(2)), .opened(Self.inner, at: Fixture.at(2)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: held).isEmpty)
    }

    @Test func `time that goes back, after an event, after a gap's end, and a gap before an earlier moment`() {
        let event: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(5)), .changed(
                Fixture.joined(Self.outer),
                at: Fixture.at(4)
            ),
        ]
        #expect(SessionStreamAudit.rules(in: event) == [.timeWentBack(.eventBeforeEarlierEvent)])
        let gapEnd: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(0)), .gap(Fixture.gap(0, 5)),
            .changed(Fixture.joined(Self.outer), at: Fixture.at(4)),
        ]
        #expect(SessionStreamAudit.rules(in: gapEnd) == [.timeWentBack(.eventBeforeGapEnd)])
        let gap: [SessionEvent] = [.resynchronized, .opened(Self.outer, at: Fixture.at(5)), .gap(Fixture.gap(4, 6))]
        #expect(SessionStreamAudit.rules(in: gap) == [.timeWentBack(.gapBeforeEarlierMoment)])
    }

    @Test func `a marker with no run, a change in a run, another gap in a run`() {
        #expect(SessionStreamAudit.rules(in: [.resynchronized, .resynchronized]) == [
            .brokenResync(.markerWithoutResync),
        ])
        let change: [SessionEvent] = [.opened(Self.outer, at: Fixture.at(0)), .changed(Self.outer, at: Fixture.at(0))]
        #expect(SessionStreamAudit.rules(in: change, finished: false) == [.brokenResync(.changeInResync)])
        let gap: [SessionEvent] = [.gap(Fixture.gap(0, 1)), .resynchronized]
        #expect(SessionStreamAudit.rules(in: gap) == [.brokenResync(.otherGapInResync)])
    }

    @Test func `a resync that restates a session and ends it, or ends one the reader did not hold`() {
        let over = Fixture.ended(Self.outer, lastSeen: 0, foundGone: 1)
        let both: [SessionEvent] = [
            .opened(Self.outer, at: Fixture.at(0)), .resynchronized, .gap(Fixture.gap(0, 2, .subscriberFellBehind)),
            .opened(Self.outer, at: Fixture.at(2)), .ended(over, at: Fixture.at(2)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: both) == [.brokenResync(.openedAndEnded)])
        let notHeld: [SessionEvent] = [
            .resynchronized, .gap(Fixture.gap(0, 2, .subscriberFellBehind)), .ended(over, at: Fixture.at(2)),
            .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: notHeld) == [.notOpened])
    }

    @Test func `a resync that reports a moment after its own, or a gap not from the last moment given`() {
        let after: [SessionEvent] = [
            .resynchronized, .gap(Fixture.gap(0, 2, .subscriberFellBehind)), .opened(Self.outer, at: Fixture.at(3)),
            .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: after) == [.brokenResync(.momentAfterResync)])
        let late: [SessionEvent] = [
            .resynchronized, .opened(Self.outer, at: Fixture.at(1)), .gap(Fixture.gap(2, 3, .subscriberFellBehind)),
            .opened(Self.outer, at: Fixture.at(3)), .resynchronized,
        ]
        #expect(SessionStreamAudit.rules(in: late) == [.brokenResync(.gapNotAtLastMoment)])
    }

    @Test func `a run larger than a reader's buffer`() {
        let sessions = (0 ..< Int32(ProviderStream.bufferLimit - 1)).map { Fixture.session(1000 + $0) }
        let opening = sessions.map { SessionEvent.opened($0, at: Fixture.at(0)) } + [.resynchronized]
        #expect(SessionStreamAudit.rules(in: opening) == [.brokenResync(.tooLarge)])
        #expect(SessionStreamAudit.rules(in: Array(opening.dropFirst())).isEmpty)
    }

    @Test func `a run never ended, where it must have been`() {
        #expect(SessionStreamAudit.rules(in: [.opened(Self.outer, at: Fixture.at(0))]) == [
            .brokenResync(.runNotEnded),
        ])
        #expect(SessionStreamAudit.rules(in: [.opened(Self.outer, at: Fixture.at(0))], finished: false).isEmpty)
    }

    @Test func `a session the resync left out ended inside its gap, and nothing comes for it after`() {
        let leftOut: [SessionEvent] = [
            .opened(Self.outer, at: Fixture.at(0)), .resynchronized, .gap(Fixture.gap(0, 2, .subscriberFellBehind)),
            .resynchronized, .changed(Fixture.joined(Self.outer), at: Fixture.at(3)),
        ]
        #expect(SessionStreamAudit.rules(in: leftOut) == [.afterEnd])
    }

    @Test func `violations name the event's place and its session`() {
        let stream: [SessionEvent] = [.resynchronized, .changed(Self.outer, at: Fixture.at(0))]
        let found = SessionStreamAudit.violations(in: stream)
        #expect(found == [SessionStreamAudit.Violation(index: 1, rule: .notOpened, session: Self.outer.root)])
    }
}
