// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// The status sentence after Sight stopped connections from one actor (copy guide §4, Stopped): "Stopped 1
    /// connection from Claude Code.", and "Stopped 2 connections from Claude Code." (the plural is a proposal).
    ///
    /// The count is written by `formatter` and its form chosen by `Plural`. There is no such sentence for a count
    /// below 1, which this returns as `nil`. Which status sentence is shown, and in what order, is `StatusSentence`'s,
    /// which words its stops through the same function.
    static func stoppedStatus(count: Int, actor: SentenceName, formatter: SightFormatter) -> Sentence? {
        stoppedStatus(count: count, actorPhrase: actor.actorPhrase(atStart: false, slot: .actor), formatter: formatter)
    }
}

extension Sentence {
    /// The one function that words a stopped status, from its actor as the sentence names it.
    static func stoppedStatus(count: Int, actorPhrase: String, formatter: SightFormatter) -> Sentence? {
        guard count >= 1 else { return nil }
        let key = Plural.key(for: count, one: SentenceKey.stoppedConnection, other: .stoppedConnections)
        return Sentence(body: key.text(formatter.count(count), actorPhrase))
    }
}
