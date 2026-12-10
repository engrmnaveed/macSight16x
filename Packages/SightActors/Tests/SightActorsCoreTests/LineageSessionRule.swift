// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A small seeded random number generator (SplitMix64), so any failing history can be made again from its seed.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }
}

/// An independent statement of the session rule over a history, knowing everything that happened.
///
/// A process started with a parent in a session is in that session, unless it runs an agent other than the
/// session's, which starts a new session inside it. A process replacing its program keeps its session, unless
/// the new program is another agent: then, if it was in no session, it joins its parent's session of that agent;
/// otherwise it starts a new one inside the session it was in, else its parent's. A session keeps the chain it
/// was first given, also when its root comes back to it, and that chain lists the session the process was in
/// even when the process was its root. A process in no session
/// takes its responsible process's.
struct SessionRule {
    var own: [ProcessKey: SessionRoot] = [:]
    var chains: [SessionRoot: SessionChain] = [:]
    /// How many times a process entered again a session it had been the root of.
    var reentries = 0

    mutating func started(_ key: ProcessKey, parentSession: SessionRoot?, match: AgentMatch?) {
        guard let match else {
            own[key] = parentSession
            return
        }
        own[key] = parentSession?.agent == match.agent ? parentSession : newRoot(key, match, inside: parentSession)
    }

    mutating func replaced(_ key: ProcessKey, parentSession: SessionRoot?, match: AgentMatch?) {
        let current = own[key]
        guard let match else {
            own[key] = current ?? parentSession
            return
        }
        if current?.agent == match.agent {
            return
        }
        // Only a process in no session joins its parent's session by replacing its program (review H1).
        if current == nil, parentSession?.agent == match.agent {
            own[key] = parentSession
            return
        }
        own[key] = newRoot(key, match, inside: current ?? parentSession)
    }

    private mutating func newRoot(_ key: ProcessKey, _ match: AgentMatch, inside outer: SessionRoot?) -> SessionRoot {
        let root = SessionRoot(process: key, agent: match.agent, rule: match.rule)
        if chains[root] == nil {
            var sessions = outer.map { (chains[$0]?.sessions ?? []) + [$0] } ?? []
            var leftOut = outer.flatMap { chains[$0]?.leftOut } ?? 0
            while sessions.count > SessionChain.limit {
                sessions.remove(at: 1)
                leftOut += 1
            }
            chains[root] = SessionChain(sessions: sessions, leftOut: leftOut, isComplete: true)
        } else {
            reentries += 1
        }
        return root
    }
}
