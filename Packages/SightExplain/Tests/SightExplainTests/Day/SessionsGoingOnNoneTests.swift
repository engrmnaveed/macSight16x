// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightFlows
import Testing

/// When a page may say that no agent runs: once each program that ran before Sight was asked who signed it. The
/// engine's word is made up here, and is its own in `SessionsGoingOnByTheEngineTests`.
@Suite(.timeLimit(.minutes(20)))
struct SessionsGoingOnNoneTests {
    private typealias Made = SessionsGoingOnTests

    @Test func `none is none once it was looked for`() async throws {
        let going = try await Made.telling([]).sessionsGoingOn(in: Made.snapshot([]))
        #expect(going.sessions == .known([]) && going.notStored == 0 && going.isNone)
        #expect(going.firstPassEnded)
    }

    /// An agent that ran before Sight may not be known as one yet. What was found by then is told all the same.
    @Test func `before the first pass is over none was found yet, and none is not said`() async throws {
        let none = try await Made.telling([]).sessionsGoingOn(in: Made.snapshot([], firstPassEnded: false))
        #expect(none.sessions == .known([]) && !none.firstPassEnded && !none.isNone)
        let one = try await Made.telling([Made.row(5)])
            .sessionsGoingOn(in: Made.snapshot([Made.session(5)], firstPassEnded: false))
        #expect(one.named?.count == 1 && !one.firstPassEnded && !one.isNone)
    }

    /// Where the sessions are not known, neither is whether each was looked for.
    @Test func `while observing has stopped the first pass is not told as over`() async throws {
        let telling = try await Made.telling([])
        let stopped = telling.sessionsGoingOn(in: Made.snapshot([], notObservedSince: Clock.at(50)))
        #expect(!stopped.firstPassEnded && !stopped.isNone)
        #expect(!telling.sessionsGoingOn(in: nil).firstPassEnded)
    }
}
