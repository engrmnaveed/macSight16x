// SPDX-License-Identifier: Apache-2.0

/// What the person says a program is (actors-and-agents §5). "Ask me later" is no answer, so it is not here.
public enum PersonsAnswer: Sendable, Hashable, CaseIterable {
    /// An agent: its runs are sessions.
    case agent

    /// A bot: an agent that is expected to keep running.
    case bot

    /// Just an app: it starts no session.
    case app

    /// The kind of session such a program starts, or `nil` for an app, which has none.
    public var sessionKind: SessionKind? {
        switch self {
        case .agent: .agent
        case .bot: .bot
        case .app: nil
        }
    }
}
