// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

// Fixtures for the session seam. Every session here is made up: no agent, path or process was observed on a real
// machine.

/// Sessions written by hand, for streams of session events.
enum SeamFixture {
    static let registry = EngineRegistry.matcher().identity

    /// The root of a made-up session on `pid`.
    static func root(_ pid: Int32, _ agent: AgentKey = EngineRegistry.agent) -> SessionRoot {
        SessionRoot(process: SessionFixture.key(pid), agent: agent, rule: .codeSignature)
    }

    /// A session on `pid`, started inside `outer`, first seen `firstSeen` seconds after the fixture's start.
    static func session(
        _ pid: Int32,
        _ agent: AgentKey = EngineRegistry.agent,
        inside outer: [SessionRoot] = [],
        firstSeen: Double = 0
    ) -> AgentSession {
        AgentSession(
            root: root(pid, agent),
            agent: nil,
            registry: registry,
            rootProgram: .notKnown,
            chain: SessionChain(sessions: outer, leftOut: 0, isComplete: true),
            replaced: nil,
            rootNowIn: nil,
            strength: .observed,
            firstSeen: SessionFixture.at(firstSeen),
            firstSeenIsStart: true,
            host: .launchd,
            project: SessionProject(),
            projectID: nil,
            life: .running(heldOpenBy: .root),
            end: nil,
            activity: SessionActivity(covering: [.process]),
            counts: AgentSession.Counts(),
            gaps: AgentSession.Gaps()
        )
    }

    /// The same session, ended between `lastSeen` and `foundGone` seconds after the fixture's start.
    static func ended(_ session: AgentSession, lastSeen: Double, foundGone: Double) -> AgentSession {
        var over = session
        over.life = .ended(stillRunning: 0)
        over.end = AgentSession.End(
            lastSeen: SessionFixture.at(lastSeen),
            foundGone: SessionFixture.at(foundGone),
            isExact: true
        )
        return over
    }

    /// The same session with one more process that joined it.
    static func joined(_ session: AgentSession) -> AgentSession {
        var more = session
        more.counts.joined += 1
        more.counts.membersRunning += 1
        return more
    }

    /// A gap from `from` to `to` seconds after the fixture's start.
    static func gap(_ from: Double, _ to: Double, _ reason: GapReason = .sourceFailed) -> ObservationGap {
        guard let gap = ObservationGap(from: SessionFixture.at(from), to: SessionFixture.at(to), reason: reason) else {
            preconditionFailure("A fixture gap ends no earlier than it starts.")
        }
        return gap
    }

    /// The moment `seconds` after the fixture's start.
    static func at(_ seconds: Double) -> Date {
        SessionFixture.at(seconds)
    }
}

extension SessionStreamAudit {
    /// The rules a recorded stream breaks, in order, with every run it began ended by its last event.
    static func rules(in events: [SessionEvent], finished: Bool = true) -> [Rule] {
        violations(in: events, finished: finished).map(\.rule)
    }
}
