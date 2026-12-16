// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// An agent read something a person keeps secret (copy guide §3, Sensitive read).
    ///
    /// - 1×: "Claude Code read your AWS credentials file." (the guide's example, B3).
    /// - 4×: "Read your AWS credentials file", the row's phrase beside the agent's name (B4).
    /// - 16×: as at 4×. Proposal: B5 draws no phrase for it.
    ///
    /// The thing is named by its kind (`SensitivePhrase`), never by a file's name, a path or anything read (hard rule
    /// 5). Who read it is named as a connection's actor is (`Subject.actorPhrase`): a program that outlives its session
    /// reads "A program left over from Claude Code's session", never as the agent.
    static func sensitiveRead(_ read: SensitiveRead, depth: Depth, context: SentenceContext) -> Sentence {
        let thing = SensitivePhrase(read.thing).text()
        switch depth {
        case .glance:
            let actor = read.subject.actorPhrase(atStart: true, tool: nil, context: context)
            return Sentence(body: SentenceKey.readThing.text(actor, thing))
        case .detail, .inspect:
            return Sentence(body: SentenceKey.readThingRow.text(thing))
        }
    }
}
