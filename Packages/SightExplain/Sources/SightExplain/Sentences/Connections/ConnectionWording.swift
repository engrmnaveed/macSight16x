// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// Puts a burst's form (`ConnectionForm`) into words at a depth: the actor, the tool, the destination and the amounts
/// in their slots, each slot filled only from a `SentenceName`, a fixed phrase or the formatter.
///
/// A burst with any connection not known to be opened on this Mac (`isNeutral`) is worded only in the neutral family
/// (`NeutralKey`, `NeutralRowKey`), at every depth and in every state: never with a verb that says who reached whom
/// (the lead's ruling R3 on M2-10).
struct ConnectionWording {
    let burst: Burst
    let context: SentenceContext

    /// The subject's own name, made once for the burst's words, or `nil` for a subject that has none.
    let subjectName: SentenceName?

    init(burst: Burst, context: SentenceContext) {
        self.burst = burst
        self.context = context
        subjectName = burst.subject.sentenceName(context: context)
    }

    /// Whether the burst is worded in the neutral family: a connection in it is not known to be outbound.
    var isNeutral: Bool {
        burst.notKnownOutbound > 0
    }

    /// How many connections the line had, as far as it is known.
    var count: ConnectionCount {
        ConnectionCount(burst, formatter: context.formatter)
    }

    /// The one tool behind every connection in the burst, or `nil` when the subject's own program, a tool not known,
    /// or more than one tool made them.
    var singleTool: ObservedString? {
        let tools = burst.tools
        guard tools.named.count == 1, tools.namedLeftOut == 0, tools.subjectItself == 0, tools.notKnown == 0 else {
            return nil
        }
        return tools.named.first
    }

    /// The one tool, when its name may stand in brackets or beside "through" as it is (`fitsSlot(_:)`).
    var slotTool: ObservedString? {
        singleTool.flatMap { Self.fitsSlot($0) ? $0 : nil }
    }

    /// Whether the subject's own name holds a bracket, so that its actor phrase never stands before the tool's
    /// brackets (the lead's ruling N4 on M2-10).
    var subjectHoldsBracket: Bool {
        subjectName?.marks.bracket == true
    }

    /// The tool the helper form names ("A tool Claude Code ran (npx) …"): the one tool, when the subject is an agent
    /// or a bot that acts (`Subject.runsTools`), the tool's name may stand in brackets and the agent's name holds no
    /// bracket. The helper form names it at 1×, as the guide's example does (the lead's ruling L2); otherwise the line
    /// takes the form without the tool.
    var helperTool: ObservedString? {
        burst.subject.runsTools && !subjectHoldsBracket ? slotTool : nil
    }

    /// The tool a subject that does not act carries in brackets beside its words ("a program left over from Claude
    /// Code's session (curl)"), at every depth, when the tool's name may stand there and the agent's name holds no
    /// bracket (N4).
    var bracketedTool: ObservedString? {
        burst.subject.acts || subjectHoldsBracket ? nil : slotTool
    }

    /// Whether a tool's name may stand in brackets, or between the commas of "through …,": it holds no bracket of any
    /// kind, once compatibility forms are folded ("(" and ")", "[" and "]", full-width and ornamental ones), which
    /// could close the slot and let the rest of the name read as the sentence's own words (the lead's rulings R4 and N4
    /// on M2-10; `SentenceName+Marks.swift` states the class).
    static func fitsSlot(_ tool: ObservedString) -> Bool {
        !SentenceName.holdsBracket(tool.untrusted)
    }

    /// The actor's words. At 16× (`through`) the one tool follows an actor that acts ("Claude Code, through curl,",
    /// B10), in quotation marks when its name holds sentence punctuation (N2); a tool whose name holds a bracket is not
    /// named there at all (N4), nor in brackets. A subject that does not act carries the tool in brackets at every
    /// depth (`Subject.actorPhrase`), or no tool when either name may not stand there.
    func actor(atStart: Bool, through: Bool = false) -> String {
        let subject = burst.subject
        guard subject.acts else {
            return subject.actorPhrase(atStart: atStart, tool: bracketedTool, named: subjectName, context: context)
        }
        let phrase = subject.actorPhrase(atStart: atStart, tool: nil, named: subjectName, context: context)
        guard through, let tool = slotTool else { return phrase }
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

    /// The first sentence of a held line at 1× and 16×: "Claude Code tried to send 1.2 MB to files.drop.example.", or,
    /// in the neutral family, "OpenClaw had a connection with 192.168.1.20 and tried to send 1.2 MB.".
    func heldFirst(_ held: ConnectionForm.Held, atStart: Bool, through: Bool, atLeast: Bool) -> String {
        let actor = actor(atStart: atStart, through: through)
        let amount = heldAmount(held.amount, atLeast: atLeast)
        guard isNeutral else { return HeldKey.triedToSend.text(actor, amount, destination) }
        return NeutralKey.hadAndTriedToSend.text(actor, count.phrase, destination, amount)
    }

    /// The number a hold's answer at 1× is put in the singular or plural by: its "it" is what the actor tried, after
    /// "tried to send …", and the connections, after the neutral "had 3 connections with …".
    var answerNumber: Int {
        isNeutral ? count.pluralNumber : 1
    }

    /// The agent whose scope a hold's answer added the destination to, by the name a sentence may show as it is, or
    /// `nil` for "its scope" (`SentenceName.standsAsOwner`).
    var scopeOwner: String? {
        Subject.scopeOwner(named: subjectName)
    }
}
