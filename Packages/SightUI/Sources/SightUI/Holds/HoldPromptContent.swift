// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Everything the hold prompt draws of one hold (C1; docs/engineering/views.md §12.13): `SightExplain`'s words as
/// `SightUI` sees them. The view words nothing and reads none of them.
///
/// Every control that answers is given back with `id`, the hold it was drawn for. The texts can name the site a
/// browser's hold is about, so whoever holds them drops them when the hold ends. Printing one shows none of its words.
public struct HoldPromptContent: Sendable, Hashable, Identifiable {
    /// An answer to a hold.
    public enum Answer: Sendable, Hashable, CaseIterable {
        case keepStopped
        case allowOnce
        case allowForSession
        case addToScope
    }

    /// Who opened the connections, on one line.
    public struct Who: Sendable, Hashable {
        /// What it is, for the tile and the chip.
        public let actor: ActivityLine.Actor

        /// Its name, made in `body`.
        public let name: ActivityCellText

        /// The project, made in `caption`, or `nil`.
        public let project: ActivityCellText?

        /// "through curl", made in `caption`, or `nil`.
        public let tool: ActivityCellText?

        /// Makes the line.
        public init(
            _ actor: ActivityLine.Actor,
            name: ActivityCellText,
            project: ActivityCellText? = nil,
            tool: ActivityCellText? = nil
        ) {
            self.actor = actor
            self.name = name
            self.project = project
            self.tool = tool
        }
    }

    /// Where the connections go.
    public struct Place: Sendable, Hashable {
        /// The host or the address, in the type it takes, with what is known of it as its note.
        public let name: InspectedFact.Line

        /// The service the host is on, made in `caption`, or `nil`.
        public let service: ActivityCellText?

        /// Makes a place.
        public init(_ name: InspectedFact.Line, service: ActivityCellText? = nil) {
            self.name = name
            self.service = service
        }
    }

    /// An answer drawn at full width.
    public struct Choice: Sendable, Hashable {
        /// Which answer it is.
        public let answer: Answer

        /// "Keep stopped", made in `body`.
        public let label: ActivityCellText

        /// What it does, made in `caption`.
        public let consequence: ActivityCellText

        /// What the details add to that, made in `caption`, or `nil`.
        public let detail: ActivityCellText?

        /// Makes a choice.
        public init(
            _ answer: Answer,
            label: ActivityCellText,
            consequence: ActivityCellText,
            detail: ActivityCellText? = nil
        ) {
            self.answer = answer
            self.label = label
            self.consequence = consequence
            self.detail = detail
        }
    }

    /// The step "Add to scope…" opens in place of the answers, each text made in `body`.
    public struct ScopeStep: Sendable, Hashable {
        /// "Add to scope…", which opens it.
        public let opens: ActivityCellText

        /// Exactly what would be added.
        public let sentence: ActivityCellText

        /// "Add to scope", which answers.
        public let confirm: ActivityCellText

        /// "Back", which adds nothing.
        public let back: ActivityCellText

        /// Makes the step.
        public init(
            opens: ActivityCellText,
            sentence: ActivityCellText,
            confirm: ActivityCellText,
            back: ActivityCellText
        ) {
            self.opens = opens
            self.sentence = sentence
            self.confirm = confirm
            self.back = back
        }
    }

    /// The hold.
    public let id: HoldID

    /// "Held", on the strip, made in `body`.
    public let held: ActivityCellText

    /// Who opened the connections.
    public let who: Who

    /// What was tried, made in `title`.
    public let sentence: ActivityCellText

    /// Where they go.
    public let place: Place

    /// Why they were held, up to three lines made in `caption`, strongest first.
    public let why: [ActivityCellText]

    /// The answers, in the order drawn. The one that allows nothing comes first, and each after it allows more.
    public let choices: [Choice]

    /// What `sentence` and `choices` can come to say while the hold waits, for which the view keeps room.
    public let forms: HoldPromptForms

    /// The step for the scope, or `nil` where it is not offered.
    public let scopeStep: ScopeStep?

    /// Why an answer is missing, made in `caption`, or `nil`.
    public let limit: ActivityCellText?

    /// What there is to say of the connections that wait besides the sentence, each made in `caption`.
    public let waiting: [ActivityCellText]

    /// "Pause Claude Code", made in `body`, or `nil` where nothing can pause the actor.
    public let pause: ActivityCellText?

    /// What "Show details" opens.
    public let details: HoldPromptDetails

    /// Makes a prompt's content.
    public init(
        id: HoldID,
        held: ActivityCellText,
        who: Who,
        sentence: ActivityCellText,
        place: Place,
        why: [ActivityCellText],
        choices: [Choice],
        forms: HoldPromptForms,
        scopeStep: ScopeStep?,
        limit: ActivityCellText?,
        waiting: [ActivityCellText],
        pause: ActivityCellText?,
        details: HoldPromptDetails
    ) {
        self.id = id
        self.held = held
        self.who = who
        self.sentence = sentence
        self.place = place
        self.why = why
        self.choices = choices
        self.forms = forms
        self.scopeStep = scopeStep
        self.limit = limit
        self.waiting = waiting
        self.pause = pause
        self.details = details
    }
}

extension HoldPromptContent: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "hold prompt"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
