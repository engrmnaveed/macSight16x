// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// What the policy decided about one connection and why: the input of the 16× detail (`DecisionDetail`).
///
/// Its facts are the evaluator's: the verdict, the reason code, the scope's setting for something new, the signals; and
/// the hold's answer and the provider's `canEnforce`, joined by the adapter that makes it. Optional means there is
/// none: no reason given, no hold, no enclosing agent, no setting. A fact that may not be known is `Observed`, never a
/// default: whether the filter could hold or stop connections (`canEnforce`) is, for a record made where it was not
/// kept.
///
/// The parts must agree with each other, and `init` refuses any that do not (`DecisionRefusal`), so that no sentence
/// reads as false beside them:
/// - a reason goes only with the verdicts policy-engine §2 allows it (`ReasonCode.possibleVerdicts`);
/// - only a rule or an entry of a list that did not let the connection through can be one that only may cover it;
/// - the floor of a scope's setting needs the setting, and the setting and the verdict go together (`OnNew`);
/// - the enclosing agent goes with the reason that names it, and is an agent or a bot, the only actors with sessions;
/// - the answer to a hold goes with a hold, and with a provider that can hold;
/// - a signal appears once, one that says who made the connection says who the actor is, and where the history is not
///   whole, none says that it is or that its destination is new (the history is stated once, by the facts).
///
/// It is not `Codable`: it is made again from each ticket's own records and is neither stored nor sent. Printing it
/// gives a placeholder, since it holds an actor's name.
public struct DecisionFacts: Sendable, Equatable {
    /// How whole the history is that "new" rests on: what the actor and this Mac have reached, as the decision table
    /// holds it. A sentence says a destination is new only where the history is whole, and that it may be new where it
    /// is not.
    public enum History: Sendable, Hashable, CaseIterable {
        /// Nothing was left out of the table to make it fit, and all of it can be read (policy-engine §8.2, header bits
        /// 1 and 2 clear).
        case whole
        /// Known destinations were left out to fit (header bit 2 set), or the public suffix list is not known (bit 1
        /// set) and only the exact hosts and addresses can be read, or the program is only taken to be macOS and
        /// macOS's history is not read for it: one that looks new may have been reached.
        case notWhole
    }

    /// What the policy did with the connection (policy-engine §1).
    public let verdict: Verdict

    /// Why, or `nil` when the reason is not given.
    public let reason: ReasonCode?

    /// Whether the rule or the list's entry that decided certainly covers the connection (`Decision.isConfirmed`).
    /// Where it is false it may cover it, and the sentences say no more than that. Nothing says why, so no sentence
    /// may say it either: that the program only claimed a name is one of three causes.
    public let isConfirmed: Bool

    /// The enclosing agent whose session gave the verdict, when the reason is that and the agent is known.
    public let outer: Subject?

    /// What the connection's actor is, for the words that name the kind ("this agent").
    public let actor: Subject.Kind

    /// The scope's setting for something new, which the floor of `ReasonCode.onNewFloor` is made from (read for no
    /// other reason), or `nil` where there is none to give.
    public let onNew: OnNew?

    /// How whole the history is that "new" rests on.
    public let history: History

    /// What was noticed, in any order: the detail puts them in order.
    public let signals: [DecisionSignal]

    /// How the hold stands or ended, or `nil` when the connection was not held or the hold's facts are not given.
    public let hold: HoldAnswer?

    /// Whether the provider could hold or stop a connection (`ProviderCapabilities.canEnforce`), or why not known.
    public let canEnforce: Observed<Bool>

    /// Makes a decision, or refuses parts that contradict each other.
    public init(
        verdict: Verdict,
        reason: ReasonCode?,
        isConfirmed: Bool,
        outer: Subject?,
        actor: Subject.Kind,
        onNew: OnNew?,
        history: History,
        signals: [DecisionSignal],
        hold: HoldAnswer?,
        canEnforce: Observed<Bool>
    ) throws(DecisionRefusal) {
        if let reason {
            try Self.checkReason(reason, verdict: verdict, onNew: onNew)
            guard isConfirmed || Self.canBeUnconfirmed(reason, verdict) else { throw .nothingToConfirm }
        }
        if let outer {
            guard reason == .outerSession else { throw .outerWithoutOuterSessionReason }
            guard outer.kind == .agent || outer.kind == .bot else { throw .outerNotAnAgentOrBot }
        }
        if hold != nil {
            guard verdict == .hold else { throw .holdForAnotherVerdict }
            guard canEnforce != .known(false) else { throw .holdWithoutEnforcement }
        }
        try Self.checkSignals(signals, actor: actor, history: history)
        self.verdict = verdict
        self.reason = reason
        self.isConfirmed = isConfirmed
        self.outer = outer
        self.actor = actor
        self.onNew = onNew
        self.history = history
        self.signals = signals
        self.hold = hold
        self.canEnforce = canEnforce
    }

    /// A reason goes with the verdicts policy-engine §2 allows it; the floor of a setting with the setting, and a
    /// verdict it can raise to. A pause goes with any actor: `Policy.Paused.actors` holds an `ActorRef`, an app or the
    /// system as much as an agent.
    private static func checkReason(
        _ reason: ReasonCode,
        verdict: Verdict,
        onNew: OnNew?
    ) throws(DecisionRefusal) {
        guard reason.possibleVerdicts.contains(verdict) else { throw .reasonCannotHaveVerdict }
        if reason == .onNewFloor {
            guard let onNew else { throw .onNewFloorWithoutSetting }
            guard floor(of: onNew).contains(verdict) else { throw .settingDisagreesWithVerdict }
        }
    }

    /// Whether what gave a verdict can be a rule or an entry that only may cover the connection: one that lets nothing
    /// through (`MatchUse`), of the connection's own session or of the one around it.
    private static func canBeUnconfirmed(_ reason: ReasonCode, _ verdict: Verdict) -> Bool {
        switch reason {
        case .rule, .alwaysAsk, .never, .outerSession: verdict != .pass
        case .pausedActor, .pausedAllAgents, .grant, .watch, .inScope, .inScopeNew, .lockdown, .scored, .onNewFloor,
             .destinationNotKnown, .noScope, .otherAccount:
            false
        }
    }

    /// The verdicts a floor of a setting can be: `OnNew.note` is "Note it when it is new", `hold` and `stop` are
    /// "Hold it" and "Stop it", and `scored` is "at least Note", so the score's own Hold can stand beside it.
    static func floor(of setting: OnNew) -> Set<Verdict> {
        switch setting {
        case .note: [.note]
        case .scored: [.note, .hold]
        case .hold: [.hold]
        case .stop: [.stop]
        }
    }

    /// A signal appears once, "an agent made it" says who the actor is, and, where the history is not whole, no signal
    /// says that it is or that its destination is new: the history is stated by the facts and by the signals,
    /// and the two cannot disagree.
    private static func checkSignals(
        _ signals: [DecisionSignal],
        actor: Subject.Kind,
        history: History
    ) throws(DecisionRefusal) {
        guard Set(signals.map(\.kind)).count == signals.count else { throw .signalGivenTwice }
        for signal in signals {
            if case let .autonomousActor(autonomy) = signal.fact {
                let kind: Subject.Kind = autonomy == .agent ? .agent : .bot
                guard actor == kind else { throw .signalDisagreesWithActor }
            }
            guard history == .whole || !signal.fact.claimsWholeHistory else { throw .signalClaimsWholeHistory }
        }
    }
}

extension DecisionSignal.Fact {
    /// Whether the signal says the history it rests on is whole, or that its destination is new, which only a whole
    /// history can say.
    var claimsWholeHistory: Bool {
        switch self {
        case let .newForActor(historyComplete), let .newForMac(historyComplete): historyComplete
        case let .upload(_, _, destination, _): destination == .new
        case .autonomousActor, .movesDataOut, .bareAddress, .onlyClaimedName, .notRecognized, .ownerNotCertain,
             .sensitiveRead, .unusualPort, .manyLocalDevices, .away, .lowersScore:
            false
        }
    }
}

extension DecisionFacts: PlaceholderPrinting {
    /// A fixed placeholder. The enclosing agent's name is never printed.
    public static let placeholder = "<decision>"
}
