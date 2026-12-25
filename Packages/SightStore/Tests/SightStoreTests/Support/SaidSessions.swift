// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions
import SightCore
import SightExplain

/// A session source with one word on who goes on, whatever happens.
struct SaidSessions: SessionSource {
    let word: SessionSnapshot

    func snapshot() -> SessionSnapshot {
        word
    }

    func events() -> AsyncStream<SessionEvent> {
        AsyncStream { $0.finish() }
    }

    func attribution(of _: ProcessKey) -> SessionAttribution {
        .notYetSeen
    }
}

extension DayTelling {
    /// The sessions that go on by a snapshot taken after this day was told, for the person whose Mac it is.
    func sessionsGoingOn(in snapshot: SessionSnapshot) async -> SessionsGoingOn {
        await RunningSessions(SaidSessions(word: snapshot), personUserID: 501).now(in: sessions)
    }
}
