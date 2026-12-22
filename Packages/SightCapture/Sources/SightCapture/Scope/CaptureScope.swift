// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a recording may take in: whose connections, and which of them (filter-language.md §12).
///
/// A connection is in the scope only when all of this is known and so: a program of `account` made it, one of
/// `subjects` names it, and `narrowing` answers yes. Anything not known leaves it out.
///
/// It is made only from a filter or from one connection, and only when nothing would be recorded that the filter does
/// not pick. What it cannot hold is refused (`CaptureScopeRefusal`), never left out. A scope is about what comes next:
/// it holds the sessions that were running when it was made, and one that starts later is not in it.
public struct CaptureScope: Sendable, Hashable {
    /// Whose connections, or which one.
    public enum Subject: Sendable, Hashable {
        /// Every session and program of an agent or a bot, recognized by its registry entry's signature rule. Never by
        /// a name, and never by the place of a file.
        case actor(CaptureActorID)
        /// One session.
        case session(SessionID)
        /// One connection.
        case connection(ConnectionID)
    }

    /// The numeric account of the person who records. A program of another account is never in the scope, root's
    /// included, whoever it is.
    public let account: UInt32

    /// Whose connections. Never empty.
    public let subjects: Set<Subject>

    /// Which of their connections, by facts a connection's record has when it starts: `host:`, `address:`, `port:`,
    /// `dir:` and four words of `protocol:`. The empty filter for all of them.
    public let narrowing: Filter

    /// The filter it was made from, with each actor written as its identifier.
    private let filter: Filter?

    /// The scope written as a filter, each actor by its registry identifier, or `nil` for one connection, which no
    /// filter names. With the same actors and sessions to name, it gives this scope again.
    public var text: String? {
        filter?.text
    }

    init(account: UInt32, subjects: Set<Subject>, narrowing: Filter, filter: Filter?) {
        self.account = account
        self.subjects = subjects
        self.narrowing = narrowing
        self.filter = filter
    }

    /// The scope of one connection, for the person whose numeric account is `account`. Refused when the connection is
    /// another account's, or not an agent's or a bot's.
    public init(_ connection: CaptureCandidates.Connection, for account: UInt32) throws(CaptureScopeRefusal) {
        if let reason = connection.account.captureRefusal(for: account) ?? connection.kind.captureRefusal {
            throw CaptureScopeRefusal(reason, terms: 0 ..< 0)
        }
        self.init(
            account: account,
            subjects: [.connection(connection.id)],
            narrowing: Filter(subject: .connections, root: nil),
            filter: nil
        )
    }

    /// The scope a filter for connections gives, or the first reason it gives none. The work is linear in the filter
    /// and, for each `session:` in it, in the names of the running sessions.
    public init(_ filter: Filter, among candidates: CaptureCandidates) throws(CaptureScopeRefusal) {
        self = try CaptureScopeReader.scope(of: filter, among: candidates)
    }
}
