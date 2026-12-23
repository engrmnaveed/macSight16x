// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What the filter tells the app of each flow that waits: the hold it waits on, and that hold's terms.
///
/// It is shown and never stored (`HeldFlow`).
public struct HoldRequest: Sendable, Equatable, Codable {
    /// The hold the flow waits on. Flows that share it are one hold.
    public let hold: HoldID

    /// The flow.
    public let flow: HeldFlow

    /// The hold's terms, the same for every flow on it.
    public let terms: HoldTerms

    /// Makes a request.
    public init(hold: HoldID, flow: HeldFlow, terms: HoldTerms) {
        self.hold = hold
        self.flow = flow
        self.terms = terms
    }
}

/// The person's answer to one hold.
///
/// One that lasts changes the policy, and that comes first (`Policy.applying`): the app answers only once the changed
/// policy was admitted, compiled, stored and sent. If it was refused the app sends no answer, and the hold waits on.
public struct HoldResolution: Sendable, Equatable, Codable {
    /// An answer, with what it needs.
    public enum Answer: Sendable, Equatable, Codable {
        /// Keep it stopped.
        case keepStopped
        /// Let these flows through: those the prompt had drawn when the person chose (`HoldPrompt.flows`). One that has
        /// closed since is passed over. One that joined since, which the person did not see, stays held, on a hold of
        /// its own.
        case allowOnce([ConnectionID])
        /// Let every flow that waits on it through under this grant. It is in force already, so a flow that comes a
        /// moment later is not held again, and one that came a moment before is let through as well.
        case allowForSession(Grant)
        /// Let every flow that waits on it through. The entry is in force already, as a grant is. A flow the new table
        /// still would not pass is to stay held, once the filter's own table is asked of each (policy-engine §6).
        case addToScope

        /// The choice it answers with.
        public var choice: HoldChoice {
            switch self {
            case .keepStopped: .keepStopped
            case .allowOnce: .allowOnce
            case .allowForSession: .allowForSession
            case .addToScope: .addToScope
            }
        }
    }

    /// The hold it answers.
    public let hold: HoldID

    /// The flows the prompt had drawn when the person chose (`HoldPrompt.drawn`), 512 at most: 16 holds of one actor.
    /// They change nothing of what the answer covers. A flow it ends that is not among them came too late for the
    /// person to be told of it, and the record says so (`HoldEnd.flowsNotShown`).
    public let drawn: [ConnectionID]

    /// The answer.
    public let answer: Answer

    /// Makes the answer to a prompt, given as the prompt was drawn when the person chose.
    public init(_ prompt: HoldPrompt, answer: Answer) {
        self.init(hold: prompt.hold, drawn: prompt.drawn, answer: answer)
    }

    init(hold: HoldID, drawn: [ConnectionID], answer: Answer) {
        self.hold = hold
        self.drawn = drawn
        self.answer = answer
    }
}

/// What came of an answer, with every hold that ended by the time it was given.
///
/// `ends` may be stored as a `HoldEnd` may be. `left` is shown and never stored, as every request is.
public struct HoldReply: Sendable, Equatable, Codable {
    /// Whether the answer was taken.
    public enum Result: String, Sendable, Codable, Hashable, CaseIterable {
        /// It ended the hold.
        case taken
        /// The hold does not wait: it timed out, it was answered already, or there never was one. Nothing changed.
        case notWaiting
        /// The choice would not change the outcome, so it is not one the hold offers: for an Allow once, none of the
        /// flows it names still waits. The hold still waits.
        case choiceNotOffered
        /// The grant is not for this hold's session and destination, or is not live. The hold still waits.
        case grantDoesNotFit
    }

    /// Whether the answer was taken.
    public let result: Result

    /// The holds that ended, in the order they did: first any that had timed out, then those the answer ended.
    public let ends: [HoldEnd]

    /// The flows of the answered hold that an Allow once did not name. They wait on, all on one hold of their own,
    /// which the last of `ends` made room for.
    public let left: [HoldRequest]

    init(result: Result, ends: [HoldEnd], left: [HoldRequest] = []) {
        self.result = result
        self.ends = ends
        self.left = left
    }
}

/// What became of a flow the evaluator answered Hold for, with every hold that ended by then.
public struct HoldAdmission: Sendable, Equatable {
    /// What became of the flow.
    public enum Outcome: Sendable, Equatable {
        /// It is not held. It goes through, no hold ends and nothing is recorded: it is another person's
        /// (`HeldFlow.isOtherAccount`).
        case notHeld
        /// It waits. The request is for the app.
        case waits(HoldRequest)
        /// It is stopped: the person kept the same program and destination stopped.
        case keptStopped(KeptStop)
        /// It did not wait, and its own hold is the last of `ends`.
        case endedAtOnce
    }

    /// What became of the flow.
    public let outcome: Outcome

    /// The holds that ended, in the order they did.
    public let ends: [HoldEnd]
}
