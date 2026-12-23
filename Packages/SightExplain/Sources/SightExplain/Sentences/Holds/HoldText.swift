// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// Everything the hold prompt says (C1), in words made once, for a view to draw as they are.
///
/// - Where the flows go is read from the prompt as an answer reads it (`HoldPrompt.reach`), so a control names what its
///   answer covers and nothing narrower. A name the program only claimed is nowhere in it, the details included.
/// - An amount, a first contact or "nothing leaves" is said only where the prompt or the decision knows it.
/// - Only the answers the prompt offers have a control. Where one is missing, `limit` says why in one line.
/// - Every name is a span (`NameSpan`), so that a view draws it in a style no name can imitate. Printing a text gives
///   placeholders.
///
/// It can name the site a browser's hold is about, so whoever holds one drops it when the hold ends, and stores, logs
/// and titles nothing with it (`docs/decisions.md` #98). The countdown is `Sentence.holdCountdown(_:at:formatter:)`,
/// and what is said when an answer came too late or was refused is `HoldNotice`.
public struct HoldText: Sendable, Hashable {
    /// Who opened the flows, on one line.
    public struct Who: Sendable, Hashable {
        /// "Claude Code".
        public let name: Sentence

        /// What the name is of, for the chip and the glyph beside it. A program left over from a session is a program.
        public let kind: Subject.Kind

        /// "acme-api", or `nil` when there is no project or no name to show for it.
        public let project: Sentence?

        /// "through curl", or `nil` when the subject's own program opened the flow, or none can be named here.
        public let tool: Sentence?
    }

    /// What the name of a place is, so that a view can set it in its type without reading it.
    public enum PlaceKind: Sendable, Hashable, CaseIterable {
        case host
        case address
        /// Words: "This Mac".
        case thisMac
        /// Words where a fact is missing: "Not known".
        case notKnown
    }

    /// Where the flows go.
    public struct Place: Sendable, Hashable {
        /// The host, the address where no name is bound to it, "This Mac" or "Not known".
        public let name: Sentence

        /// Which of them it is.
        public let kind: PlaceKind

        /// The service the host is on, by a domain of the service's own, or `nil`.
        public let service: Sentence?

        /// What is known of it: "Not recognized. No app on this Mac other than a browser has contacted it before.", or
        /// `nil` when there is nothing to say.
        public let caption: Sentence?
    }

    /// One of the answers drawn at full width.
    public struct Choice: Sendable, Hashable {
        /// Which answer it is.
        public let choice: HoldChoice

        /// "Keep stopped".
        public let label: Sentence

        /// What it does, under the label: "Nothing leaves. Claude Code keeps working."
        public let consequence: Sentence

        /// What the details add to that, or `nil`: "At most 24 hours."
        public let detail: Sentence?
    }

    /// The step that "Add to scope…" opens in place of the answers: exactly what would be added, before it is.
    public struct ScopeStep: Sendable, Hashable {
        /// What `sentence` names. The answer carries it, and adds this or nothing: what the policy is compiled with can
        /// change between the drawing and the click, and with it what an entry would be for.
        public let target: AnswerTarget

        /// "Add to scope…", which opens it.
        public let opens: Sentence

        /// "Adds files.drop.example to Claude Code's scope for acme-api."
        public let sentence: Sentence

        /// "Add to scope", which answers.
        public let confirm: Sentence

        /// "Back", which adds nothing.
        public let back: Sentence
    }

    /// What "Show details" opens, under the footer.
    public struct Details: Sendable, Hashable {
        /// "Host", whole, where the sentences above show only the end of a long one, or `nil`.
        public let host: InspectorField?

        /// "Address and port", of the first flow.
        public let address: InspectorField

        /// Every port the waiting flows reach, where `waiting` had no room for them all, or `nil`.
        public let ports: Sentence?

        /// The reason's sentence, or `nil` when none is given.
        public let reason: Sentence?

        /// Every signal, strongest first, each with its strength as a word.
        public let signals: [DecisionDetail.SignalLine]
    }

    /// The hold it is about. Every control that answers carries it.
    public let hold: HoldID

    /// "Held", on the strip.
    public let held: Sentence

    /// Who opened the flows.
    public let who: Who

    /// What was tried: "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize."
    public let sentence: Sentence

    /// How many flows wait and on which ports, what had left already, and which other holds share the prompt, each a
    /// line; or that the program gave up. Empty for one flow of which there is no more to say.
    public let waiting: [Sentence]

    /// Where the flows go.
    public let place: Place

    /// Why they were held: up to three signals, strongest first, with no final stop.
    public let why: [DecisionDetail.SignalLine]

    /// The answers drawn at full width, in the order they are listed.
    public let choices: [Choice]

    /// What `sentence` and `choices` can come to say while the hold waits. A view keeps room for the largest of each.
    public let forms: Forms

    /// The step for adding to the scope, or `nil` where that would not change the outcome.
    public let scopeStep: ScopeStep?

    /// Why an answer is missing, in one line, or `nil` when none is or there is no more to say.
    public let limit: Sentence?

    /// "Pause Claude Code", or `nil` for an actor the policy cannot name, which nothing can pause.
    public let pause: Sentence?

    /// The details.
    public let details: Details

    /// Makes the words of a prompt.
    ///
    /// - Parameters:
    ///   - facts: The prompt, and who and what it is about.
    ///   - compiler: What the policy is compiled with, which says what an answer reaches.
    ///   - knowledgeBase: The knowledge base the compiler was made from, for the services' names.
    ///   - context: The names an observed name is marked against, the suffix list and the formatter.
    public init(
        _ facts: HoldPromptFacts,
        compiler: PolicyCompiler,
        knowledgeBase: DestinationKnowledgeBase,
        context: SentenceContext
    ) throws(HoldTextRefusal) {
        let wording = HoldWording(facts: facts, compiler: compiler, knowledgeBase: knowledgeBase, context: context)
        let detail = DecisionDetail(facts.decision, context: context)
        hold = facts.prompt.hold
        held = Sentence(body: RowKey.held.text())
        who = wording.who
        sentence = wording.sentence
        waiting = wording.waiting
        place = wording.placeRow
        why = detail.strongest(Self.mostReasons)
        choices = wording.choices
        forms = wording.forms
        scopeStep = try wording.scopeStep()
        limit = wording.limit
        pause = wording.pause
        details = Details(
            host: wording.wholeHost,
            address: wording.address,
            ports: wording.everyPort,
            reason: detail.reason,
            signals: detail.signals
        )
    }

    /// The most reasons the prompt has room for (C1).
    static let mostReasons = 3

    /// "Show details" and "Hide details", for the control that opens and closes them.
    public static func detailsLabel(open: Bool) -> Sentence {
        Sentence(body: (open ? HoldAnswerKey.hideDetails : .showDetails).text())
    }
}

public extension Sentence {
    /// How long the hold still waits and what it becomes then: "Stops by itself in 0:24", or "Goes through by itself in
    /// 0:24" where no answer lets it pass. It is what the queue says (`HoldPrompt.onTimeout`), which is not always what
    /// the settings say.
    static func holdCountdown(_ prompt: HoldPrompt, at steady: Int64, formatter: SightFormatter) -> Sentence {
        let left = prompt.deadline.subtractingReportingOverflow(steady)
        let clock = formatter.countdown(.microseconds(left.overflow ? 0 : left.partialValue))
        let key: HoldPromptKey = switch prompt.onTimeout {
        case .stop: .stopsIn
        case .pass: .goesThroughIn
        }
        return Sentence(body: key.text(clock))
    }
}
