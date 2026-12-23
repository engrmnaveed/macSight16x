// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The word of the 4× row's Verdict column (B4): what the policy did with the row's connections, from the line's
/// verdict, its reason and its hold, never guessed from the kind of actor.
///
/// It says no more than the burst knows (hard rule 12). "Stopped" and "Stopped by you" are said only of a line the
/// policy stopped or the person kept stopped, or of one with a connection the policy stopped; "New" only of a note that
/// is a first contact; a row never reads "Allowed" for a connection stopped since. A line takes the strictest word any
/// of its connections earns, and for passes only one that is true of every one of them:
///
/// - **Held line:** its hold's word, unless a connection's latest record is stricter. The hold's word is "Held" while
///   it waits, "Held, answer not known" when the line closed with no answer known (`ConnectionForm.Outcome.notKnown`,
///   where the 1× line says no answer either), "Stopped by you" when kept stopped, "Stopped" when it stopped by itself,
///   and "Allowed" when the person let it through (Allow once, Allow for this session, Add to scope). A connection
///   stopped since (`Burst.Decisions.stopped`) makes it "Stopped", unless the person kept it stopped; one still held
///   (`Burst.Decisions.held`) makes a line the person let through "Held", or "Held, answer not known" once it has
///   closed.
/// - **Stopped line:** "Stopped", for any reason.
/// - **Flowing line,** by its connections' latest records (`Burst.Decisions`): "Stopped" for a connection the policy
///   stopped, then "Held" for a hold that came with no facts of a hold; otherwise "New" for a note when the line is the
///   actor's first contact, else "Noted"; otherwise "Seen only" when nothing decided on one of them (no filter ran, the
///   lead's ruling D15); otherwise "Allowed" when anything but a scope passed one, and "In scope" when a scope passed
///   every one. A line with nothing counted reads "Seen only", never "In scope".
/// - **Another account's line** reads "Seen only", whatever its connections' records say: it is there to be seen, and
///   the person's policy decides nothing for it (`../decisions.md` #62 a), so the grouper counts nothing as decided.
/// - An event that is not a connection reads "Not a connection".
public enum VerdictWord: Sendable, Hashable, CaseIterable {
    case inScope
    case allowed
    case new
    case noted
    case held
    case heldAnswerNotKnown
    case stopped
    case stoppedByYou
    case notAConnection
    case notDecided

    /// The word of a burst's row, or `nil` for a flowing or stopped burst left with no connection, which has no row
    /// (`Sentence.connection(_:at:depth:context:)`).
    public init?(_ burst: Burst) {
        switch burst.line {
        case let .held(hold):
            self = Self.held(hold.outcome, closed: burst.isClosed, decisions: burst.decisions)
        case .stopped:
            guard burst.connections > 0 else { return nil }
            self = .stopped
        case .flowing:
            guard burst.connections > 0 else { return nil }
            self = Self.flowing(burst.decisions, firstContact: burst.firstContact.forActor)
        }
    }

    /// The word as a cell shows it.
    public var text: String {
        key.text()
    }

    private var key: RowKey {
        switch self {
        case .inScope: .inScope
        case .allowed: .allowed
        case .new: .new
        case .noted: .noted
        case .held: .held
        case .heldAnswerNotKnown: .heldAnswerNotKnown
        case .stopped: .stopped
        case .stoppedByYou: .stoppedByYou
        case .notAConnection: .notAConnection
        case .notDecided: .notDecided
        }
    }

    /// A held line's word: its hold's, or the stricter word a connection's latest record earns. Also the word of the
    /// connections of a place that were in a hold with this outcome (`VerdictWord.init(_:)` of a `LedgerEntry`).
    static func held(
        _ outcome: HoldFacts.Outcome,
        closed: Bool,
        decisions: Burst.Decisions
    ) -> VerdictWord {
        let waiting: VerdictWord = closed ? .heldAnswerNotKnown : .held
        let answered: VerdictWord = switch outcome {
        case .waiting: waiting
        case .keptStoppedByYou: .stoppedByYou
        case .stoppedAtTimeout: .stopped
        case .allowedOnce, .allowedForSession, .addedToScope: .allowed
        }
        let decided: VerdictWord? = if decisions.stopped > 0 {
            .stopped
        } else if decisions.held > 0 {
            waiting
        } else {
            nil
        }
        guard let decided, decided.strictness > answered.strictness else { return answered }
        return decided
    }

    /// How strict a held line's word is: a stop, then a hold, then a pass.
    private var strictness: Int {
        switch self {
        case .stopped, .stoppedByYou: 2
        case .held, .heldAnswerNotKnown: 1
        case .inScope, .allowed, .new, .noted, .notAConnection, .notDecided: 0
        }
    }

    /// The word of connections that were in no hold.
    static func flowing(_ decisions: Burst.Decisions, firstContact: Observed<Bool>) -> VerdictWord {
        if decisions.stopped > 0 {
            return .stopped
        }
        if decisions.held > 0 {
            return .held
        }
        if decisions.noted > 0 {
            return firstContact == .known(true) ? .new : .noted
        }
        if decisions.notDecided > 0 {
            return .notDecided
        }
        if decisions.passedOtherwise > 0 {
            return .allowed
        }
        return decisions.passedInScope > 0 ? .inScope : .notDecided
    }
}
