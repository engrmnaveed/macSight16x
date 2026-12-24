// SPDX-License-Identifier: Apache-2.0

/// The Used by cell of a place's row (B9): each user the ledger lists, with what it is, so that a view draws its mark,
/// and all of them in one line, as VoiceOver and a help tag read them.
///
/// A user is named as a sentence names its actor (`Subject.actorPhrase`): an observed name that reads as another's is
/// marked, and a program that outlived its session is never called the agent. Another account's programs are not
/// named, and read "Not known".
public struct DestinationUsers: Sendable, Hashable {
    /// One user.
    public struct User: Sendable, Hashable {
        /// What its name calls it, which picks its mark (`Subject.shownKind`).
        public let kind: Subject.Kind

        /// Its name, as it stands alone or first in a line.
        public let name: Sentence
    }

    /// The users the ledger lists, in the order they were first seen.
    public let named: [User]

    /// Whether connections were made by users the ledger does not list. How many users is not known, since it counts
    /// their connections.
    public let hasOthers: Bool

    /// All of them in one line: "Claude Code, Cursor, and Codex", "Claude Code, Cursor, and 3 more", "Not known".
    public let text: Sentence

    init(_ users: LedgerUsers, context: SentenceContext) {
        named = users.named.map { user in
            let name = user.subject.actorPhrase(atStart: true, tool: nil, context: context)
            return User(kind: user.subject.shownKind, name: Sentence(body: name))
        }
        hasOthers = users.leftOut > 0
        text = Sentence(body: Self.line(users, context))
    }

    /// The most users the line names when it names every one.
    private static let most = 4

    /// All of them in one line, each name between its markers, for a sentence that begins with them (`ThisMacRow`).
    static func line(_ users: LedgerUsers, _ context: SentenceContext) -> String {
        let count = users.named.count
        let isWhole = users.leftOut == 0
        // Every one of up to four, or the first two and how many more there are, or at least are.
        let named = isWhole && count <= most ? count : min(count, 2)
        let names = users.named.prefix(named).enumerated().map { place, user in
            user.subject.actorPhrase(atStart: place == 0, tool: nil, context: context)
        }
        guard let first = names.first else { return RowKey.notKnown.text() }
        if named == count, isWhole {
            return JoinPhrase.list(names) ?? first
        }
        let more = context.formatter.count(count - named + (isWhole ? 0 : 1))
        guard names.count > 1 else { return RowKey.andAtLeastMore.text(first, more) }
        return LedgerKey.namesAndMore.text(first, names[1], isWhole ? more : ConnectionPhrase.atLeast.text(more))
    }
}
