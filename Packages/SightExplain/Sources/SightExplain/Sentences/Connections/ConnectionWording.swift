// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// Puts a burst's form (`ConnectionForm`) into words at a depth: the actor, the tool, the destination and the amounts
/// in their slots, each slot filled only from a `SentenceName`, a fixed phrase or the formatter.
struct ConnectionWording {
    let burst: Burst
    let context: SentenceContext

    /// The one tool behind every connection in the burst, or `nil` when the subject's own program, a tool not known,
    /// or more than one tool made them.
    var singleTool: ObservedString? {
        let tools = burst.tools
        guard tools.named.count == 1, tools.namedLeftOut == 0, tools.subjectItself == 0, tools.notKnown == 0 else {
            return nil
        }
        return tools.named.first
    }

    /// The tool the helper form names ("A tool Claude Code ran (npx) …"): the one tool, when the subject is an agent
    /// or a bot that acts (`Subject.runsTools`). The helper form names it at 1×, as the guide's example does (the
    /// lead's ruling L2).
    var helperTool: ObservedString? {
        burst.subject.runsTools ? singleTool : nil
    }

    /// The tool a subject that does not act carries in brackets beside its words ("a program left over from Claude
    /// Code's session (curl)"), at every depth.
    var bracketedTool: ObservedString? {
        burst.subject.acts ? nil : singleTool
    }

    /// The actor's words. At 16× (`through`) the one tool follows an actor that acts ("Claude Code, through curl,",
    /// B10); a subject that does not act carries the tool in brackets at every depth (`Subject.actorPhrase`).
    func actor(atStart: Bool, through: Bool = false) -> String {
        let subject = burst.subject
        guard subject.acts else { return subject.actorPhrase(atStart: atStart, tool: bracketedTool, context: context) }
        let phrase = subject.actorPhrase(atStart: atStart, tool: nil, context: context)
        guard through, let tool = singleTool else { return phrase }
        return JoinPhrase.throughTool.text(phrase, Subject.toolPhrase(tool, context: context))
    }

    /// Where the connections went, at 1× and 16×.
    var destination: String {
        burst.destination.sentencePhrase(context)
    }

    /// Where the connections went, in a row at 4×.
    var rowDestination: String {
        burst.destination.rowPhrase(context)
    }

    /// The sentence of a form at a depth.
    func sentence(_ form: ConnectionForm, depth: Depth) -> Sentence {
        switch depth {
        case .glance: glance(form, through: false)
        case .detail: row(form)
        case .inspect: inspect(form)
        }
    }

    /// The lead of a form: "New:" for a first contact, "Held:" for a hold that waits, was allowed or has no known
    /// answer, "Stopped:" for one kept stopped or stopped by itself and for a stopped line.
    static func lead(_ form: ConnectionForm) -> String? {
        switch form {
        case .flowing(.new):
            ConnectionPhrase.leadNew.text()
        case .flowing:
            nil
        case let .held(held):
            switch held.outcome {
            case .keptStopped, .stoppedAtTimeout: ConnectionPhrase.leadStopped.text()
            case .waiting, .allowedOnce, .allowedForSession, .addedToScope, .notKnown: ConnectionPhrase.leadHeld.text()
            }
        case .stopped:
            ConnectionPhrase.leadStopped.text()
        }
    }

    /// The amount a hold's connections tried to send: the size at 1× only when exact, and "at least" from 4×.
    func heldAmount(_ amount: ConnectionForm.Amount, atLeast: Bool) -> String {
        switch amount {
        case let .exact(size): size
        case let .atLeast(size) where atLeast: ConnectionPhrase.atLeast.text(size)
        case .atLeast, .unknown: ConnectionPhrase.data.text()
        }
    }
}
