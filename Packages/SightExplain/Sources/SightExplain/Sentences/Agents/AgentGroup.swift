// SPDX-License-Identifier: Apache-2.0

/// Which group of the Agents list a run is in, by what is known of it (B6, F3): working, idle, running (neither can be
/// told, the lead's ruling Q23 on M2-12) or a bot. The order of the cases is the order the status line names them in.
///
/// "Working" and "Idle" are never said of a run that Sight cannot tell working from waiting (`AgentRun.Activity`). A
/// bot is in its own group whatever is known of it: "Always on" says it runs, not whether it is working. A possible
/// agent is in none (plan part 4.3).
public enum AgentGroup: Sendable, Hashable, CaseIterable {
    /// Agents something was seen of in the last five minutes.
    case working
    /// Agents that Sight knows were quiet for longer.
    case idle
    /// Agents of whom neither can be told.
    case running
    /// Bots.
    case bots

    /// The group of a run.
    public init(_ run: AgentRun) {
        guard run.subject.kind != .bot else {
            self = .bots
            return
        }
        switch run.activity {
        case .working: self = .working
        case .idle: self = .idle
        case .notCovered: self = .running
        }
    }

    /// The group's title: "Working", "Idle" (F3), "Running" (a proposal, Q23) or "Bots" (B6).
    public var title: Sentence {
        Sentence(body: word.text())
    }

    /// The group's word, which is also the state of a run with no length to say.
    var word: AgentStatusKey {
        switch self {
        case .working: .working
        case .idle: .idle
        case .running: .running
        case .bots: .bots
        }
    }
}
