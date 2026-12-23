// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain

/// The number each session, program and app of the Agents list goes by on the page (`AgentRow.Identity`), so that a row
/// keeps its place, its focus and its open state from one read to the next.
///
/// A number is never given to anything else: what leaves the list and comes back has a new one. Only what the last read
/// listed is kept, so it never grows past the list. It is a value: a read works on a copy, and the feed keeps the copy
/// of a read it publishes, so a read that was dropped takes no number and gives none away.
struct AgentsIdentities: Sendable {
    /// What a row stands for: an actor, in its session if it has one, under an account. It is what the timeline has as
    /// one actor (`BurstKey.Subject`).
    struct Key: Hashable {
        let actor: ActorID
        let session: SessionID?
        let account: Subject.Account

        init(_ subject: Subject) {
            actor = subject.id
            session = subject.session
            account = subject.account
        }
    }

    private var numbers: [Key: UInt64] = [:]
    private var listed: [Key: UInt64] = [:]
    private var last: UInt64 = 0

    /// The number of a subject, the one it had at the read before if it was listed then.
    mutating func number(of subject: Subject) -> UInt64 {
        let key = Key(subject)
        if let number = listed[key] ?? numbers[key] {
            listed[key] = number
            return number
        }
        last += 1
        listed[key] = last
        return last
    }

    /// Ends a read: what it did not list is forgotten.
    mutating func endRead() {
        numbers = listed
        listed = [:]
    }
}
