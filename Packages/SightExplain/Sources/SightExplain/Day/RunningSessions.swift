// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions

/// Where a page of who runs learns which sessions go on: the session engine, asked each time for the day that was just
/// told, and never before it.
///
/// Of a snapshot that is older than the day, one could say that no agent runs beside a session that started since. So
/// nobody hands one in: it is asked for here, with the day in hand.
public struct RunningSessions: Sendable {
    private let answer: @Sendable (DaySessions) async -> SessionsGoingOn

    /// Makes it from the session engine, or from `nil` where the service that has it could not start, and the user ID
    /// of the person whose day it is.
    public init(_ engine: (any SessionSource)?, personUserID: UInt32) {
        self.init { await $0.goingOn(in: engine?.snapshot(), personUserID: personUserID) }
    }

    /// The same, with what the answer is: a test of a page gives its own, and needs no engine.
    public init(answer: @escaping @Sendable (DaySessions) async -> SessionsGoingOn) {
        self.answer = answer
    }

    /// The sessions that go on now, by what a telling that has come knows of the day's (`DayTelling.sessions`).
    public func now(in day: DaySessions) async -> SessionsGoingOn {
        await answer(day)
    }

    /// Which of the day's apps have an agent inside now, for a page that lists the day's programs and not who runs.
    public func agentsInside(in day: DaySessions) async -> AgentsInside {
        guard case let .known(sessions) = await now(in: day).sessions else { return .none }
        return AgentsInside(sessions)
    }
}
