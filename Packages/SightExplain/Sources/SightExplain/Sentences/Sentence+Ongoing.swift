// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// An actor has a connection open now (copy guide §3, Ongoing).
    ///
    /// - 1×: "Claude Code is talking to Anthropic." (the guide's example, B3).
    /// - 4×: "Talking to Anthropic", the row's phrase beside the actor's name (B4).
    /// - 16×: as at 4×. Proposal: B5 draws no phrase for it.
    ///
    /// The destination is a service's name or a host (`SentenceName(host:suffixes:)`). Which one a connection reads
    /// as, and the address form for a connection with no name, are pull request D's, with its input type. An actor
    /// whose name reads as another reads "A program named …", and a name with nothing readable reads "A program with no
    /// readable name" or "a service with no readable name": proposals.
    static func ongoing(actor: SentenceName, destination: SentenceName, depth: Depth) -> Sentence {
        switch depth {
        case .glance:
            Sentence(body: SentenceKey.isTalkingTo.text(
                actor.actorPhrase(atStart: true, slot: .actor),
                destination.destinationPhrase()
            ))
        case .detail, .inspect:
            Sentence(body: SentenceKey.talkingToRow.text(destination.destinationPhrase()))
        }
    }
}
