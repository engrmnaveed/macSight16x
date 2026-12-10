// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// Made-up processes, agents and times for the session rules. Nothing here was observed on a real machine.
enum SessionFixture {
    /// A moment on the stream's clock. Rules take times as arguments, so tests choose them.
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// The moment `seconds` after `start`.
    static func at(_ seconds: Double) -> Date {
        start.addingTimeInterval(seconds)
    }

    /// A process key whose start is made from its pid, so keys with different pids never collide.
    static func key(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_795_000_000_000_000 + Int64(pid) * 1000)
    }

    /// The root of a session of a made-up agent.
    static func root(
        pid: Int32 = 100,
        agent: String = "example-agent",
        rule: MatchRule = .codeSignature
    ) -> SessionRoot {
        SessionRoot(process: key(pid), agent: AgentKey(rawValue: agent), rule: rule)
    }

    /// A member of a session.
    static func member(
        _ pid: Int32,
        _ role: SessionMember.Role,
        running: Bool
    ) -> SessionMember {
        SessionMember(process: key(pid), role: role, isRunning: running)
    }

    /// A process that hosts a session, as the host walk keeps it: a key, a program path and who signed it.
    static func hostProcess(
        _ pid: Int32,
        path: Observed<ObservedString> = .unknown(.notReported)
    ) -> HostProcess {
        HostProcess(process: key(pid), executablePath: path, signing: .unknown(.notReported))
    }
}
