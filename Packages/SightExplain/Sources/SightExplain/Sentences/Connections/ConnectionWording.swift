// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// Puts a burst's form (`ConnectionForm`) into words at a depth: the actor, the tool, the destination and the amounts
/// in their slots, each slot filled only from a `SentenceName`, a fixed phrase or the formatter.
///
/// A burst with any connection not known to be opened on this Mac (`isNeutral`) is worded only in the neutral family
/// (`NeutralKey`, `NeutralRowKey`), at every depth and in every state: never with a verb that says who reached whom
/// (the lead's ruling R3 on M2-10).
///
/// A flowing line's sentence at 1× and 16× takes the day's verb (`ConnectionVerb`). Whoever makes one says which: with
/// a verb assumed, a new line on a day of looks would say "talking to" and nothing would tell. No source of a day that
/// takes "connected to" holds or stops anything.
struct ConnectionWording {
    let burst: Burst
    let context: SentenceContext
    let verb: ConnectionVerb

    /// What stands where the destination's name would in a line for several places: "13 addresses", "Gmail and
    /// Telegram". `nil` in a line for one.
    private let places: String?

    /// The one tool, when its name may stand in brackets or beside "through" as it is (`fitsSlot(_:)`), read once.
    let slotTool: ObservedString?

    init(burst: Burst, context: SentenceContext, verb: ConnectionVerb, places: String? = nil) {
        self.burst = burst
        self.context = context
        self.verb = verb
        self.places = places
        slotTool = Self.singleTool(of: burst).flatMap { Self.fitsSlot($0) ? $0 : nil }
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
    static func singleTool(of burst: Burst) -> ObservedString? {
        let tools = burst.tools
        guard tools.named.count == 1, tools.namedLeftOut == 0, tools.subjectItself == 0, tools.notKnown == 0 else {
            return nil
        }
        return tools.named.first
    }

    /// The tool the helper form names ("A tool Claude Code ran (npx) …"): the one tool, when the subject is an agent
    /// or a bot that acts (`Subject.runsTools`), the tool's name may stand in brackets and the agent's name holds no
    /// bracket. The helper form names it at 1×, as the guide's example does (the lead's ruling L2); otherwise the line
    /// takes the form without the tool.
    var helperTool: ObservedString? {
        guard burst.subject.runsTools, let tool = slotTool, !burst.subject.nameHoldsBracket else { return nil }
        return tool
    }

    /// The tool a contact is told of in the helper form at 1×: never another account's, since the form has no place to
    /// say whose it is.
    var contactTool: ObservedString? {
        isAnotherAccounts ? nil : helperTool
    }

    /// The two names of the helper form, or `nil` for a contact that does not take it. The subject is named as the
    /// agent whose tool it was: the sentence does not say it did something.
    var helper: (agent: String, tool: String)? {
        contactTool.map {
            (actor(atStart: false, slot: .agent), Subject.bracketedToolPhrase($0, context: context))
        }
    }

    /// The tool a subject that does not act carries in brackets beside its words ("a program left over from Claude
    /// Code's session (curl)"), at every depth, when the tool's name may stand there and the agent's name holds no
    /// bracket (N4).
    var bracketedTool: ObservedString? {
        guard !burst.subject.acts, let tool = slotTool, !burst.subject.nameHoldsBracket else { return nil }
        return tool
    }

    /// Whether a tool's name may stand in brackets, or between the commas of "through …,": it holds no bracket of any
    /// kind, once compatibility forms are folded ("(" and ")", "[" and "]", full-width and ornamental ones), which
    /// could close the slot and let the rest of the name read as the sentence's own words (the lead's rulings R4 and N4
    /// on M2-10; `SentenceName+Marks.swift` states the class).
    static func fitsSlot(_ tool: ObservedString) -> Bool {
        !SentenceName.holdsBracket(name: tool)
    }

    /// Whether the connections are another account's (`../decisions.md` #62 a), whose sentences say whose they are and
    /// where they went by the address alone.
    var isAnotherAccounts: Bool {
        burst.subject.account == .another
    }

    /// The actor's words in a sentence. At 16× (`through`) the one tool follows an actor that acts ("Claude Code,
    /// through curl,", B10), in quotation marks as a reading quotes a name outside brackets (N2, G2); a tool whose name
    /// holds a bracket is not named there at all (N4), nor in brackets. For another account's connection the words say
    /// so after the actor and before the tool: "sync-helper, in another account on this Mac,".
    func actor(atStart: Bool, through: Bool = false, slot: NameSpan.Slot = .actor) -> String {
        let phrase = actorAlone(atStart: atStart, slot: slot)
        let tool = through && burst.subject.acts ? slotTool.map { Subject.toolPhrase($0, context: context) } : nil
        return switch (isAnotherAccounts, tool) {
        case (false, nil): phrase
        case let (false, tool?): JoinPhrase.throughTool.text(phrase, tool)
        case (true, nil): JoinPhrase.inAnotherAccount.text(phrase)
        case let (true, tool?): JoinPhrase.inAnotherAccountThroughTool.text(phrase, tool)
        }
    }

    /// The actor's words with nothing after them, as a column or a field names it, where the cells beside it say whose
    /// account it is and which tool it used. A subject that does not act carries the one tool in brackets at every
    /// depth (`Subject.actorPhrase`), or no tool when either name may not stand there.
    func actorAlone(atStart: Bool, slot: NameSpan.Slot = .actor) -> String {
        let subject = burst.subject
        guard subject.acts else { return subject.actorPhrase(atStart: atStart, tool: bracketedTool, context: context) }
        return subject.actorPhrase(atStart: atStart, tool: nil, context: context, slot: slot)
    }

    /// Where the connections went, at 1× and 16×. Another account's address stands as it is ("192.0.2.17"): Sight looks
    /// for no name there, so it does not say that it doesn't recognize the address, which marks a destination worth a
    /// look. In a line for several places it names or counts them.
    var destination: String {
        if let places {
            return places
        }
        if isAnotherAccounts, case let .address(address, _) = burst.destination.naming {
            return address.sentenceText
        }
        return burst.destination.sentencePhrase(context)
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
    /// in the neutral family, "OpenClaw had a connection with 192.168.1.20 and tried to send 1.2 MB.". A destination
    /// that is not kept is left out (`notKeptHeld(actor:amount:)`).
    func heldFirst(_ held: ConnectionForm.Held, atStart: Bool, through: Bool, atLeast: Bool) -> String {
        let actor = actor(atStart: atStart, through: through)
        let amount = heldAmount(held.amount, atLeast: atLeast)
        if let first = notKeptHeld(actor: actor, amount: amount) {
            return first
        }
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
        burst.subject.scopeOwner(context: context)
    }
}
