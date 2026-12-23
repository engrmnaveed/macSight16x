// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// What the hold prompt's words are made from (`HoldText`): the prompt as the queue has it, and what the policy does
/// not carry, the names of who opened the flows and what was noticed about them.
///
/// Where the flows go is not among them. The words read it from the prompt itself, as an answer does
/// (`HoldPrompt.reach`), so what the person reads and what their answer covers are one destination. So a name the
/// program only claimed cannot be passed in here either.
///
/// `init` refuses parts that are not of one hold (`HoldTextRefusal`). It is not `Codable`: it can name where a browser
/// connected, which is shown for as long as the hold waits and stored nowhere (`docs/decisions.md` #98). Printing it
/// gives a placeholder.
public struct HoldPromptFacts: Sendable, Equatable {
    /// What the prompt asks about.
    public let prompt: HoldPrompt

    /// Who opened the flows, as they were when the first was held. What is said of who tried what stays as it was then,
    /// so that nothing the program does afterwards changes it.
    public let subject: Subject

    /// Whether the root of the subject's session is known to have exited since. Only what an answer does depends on it.
    /// It says nothing of a subject with no session.
    public private(set) var hasSinceExited: Bool

    /// The program that opened the first of them, where that is not the subject's own.
    public let tool: ConnectionActivity.Tool

    /// The name of the project the session works in, as observed, or why Sight has none; `nil` for a subject with no
    /// session.
    public let project: Observed<ObservedString>?

    /// What was decided about the first flow, and what was noticed.
    public let decision: DecisionFacts

    /// Joins the parts, or refuses parts that are not of one hold.
    public init(
        prompt: HoldPrompt,
        subject: Subject,
        tool: ConnectionActivity.Tool,
        project: Observed<ObservedString>?,
        decision: DecisionFacts,
        hasSinceExited: Bool = false
    ) throws(HoldTextRefusal) {
        guard !prompt.first.isOtherAccount, subject.account == .person else { throw .anotherAccount }
        guard Self.matches(subject, prompt.first.key.actor), (project != nil) == (subject.session != nil) else {
            throw .subjectOfAnotherHold
        }
        guard decision.verdict == .hold, decision.reason == nil || decision.reason == prompt.first.reason else {
            throw .decisionOfAnotherHold
        }
        self.prompt = prompt
        self.subject = subject
        self.tool = tool
        self.project = project
        self.decision = decision
        self.hasSinceExited = hasSinceExited
    }

    /// The same facts before or after the root of the subject's session exited.
    func with(hasSinceExited: Bool) -> HoldPromptFacts {
        var changed = self
        changed.hasSinceExited = hasSinceExited
        return changed
    }

    /// Whether the subject can be the flow's actor: it has a session where the actor is one, and the registry's name
    /// for that session's agent where it has one. The words say of a session what an answer does to it, so a subject
    /// without one must not stand for one.
    private static func matches(_ subject: Subject, _ actor: FlowActor) -> Bool {
        guard case let .session(session) = actor else { return subject.session == nil }
        guard subject.session != nil else { return false }
        guard case let .registered(entry) = subject.name else { return true }
        return Array(entry.key.rawValue.utf8) == Array(session.root.agent.rawValue.utf8)
    }
}

extension HoldPromptFacts: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<hold prompt facts>"
}
