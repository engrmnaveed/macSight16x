// SPDX-License-Identifier: Apache-2.0

/// What the update window draws, as values and whole sentences (M6-02, docs/engineering/views.md §19.5). Its buttons do
/// what the app says they do: the view knows nothing of an updater.
public struct UpdatePage<Action: Sendable & Hashable>: Sendable, Hashable {
    /// What changed in the version that is offered.
    public struct Notes: Sendable, Hashable {
        let heading: String
        let spokenName: String
        let lines: [String]

        /// Makes the notes from their heading, the name VoiceOver reads all of them under, and their lines, each of
        /// them plain text.
        public init(heading: String, spokenName: String, lines: [String]) {
            self.heading = heading
            self.spokenName = spokenName
            self.lines = lines
        }
    }

    /// One button.
    public struct Button: Sendable, Hashable {
        let title: String
        let action: Action

        /// Makes a button that does this.
        public init(title: String, action: Action) {
            self.title = title
            self.action = action
        }
    }

    /// The window's buttons, by what they are to the person. There may be none.
    public struct Buttons: Sendable, Hashable {
        /// What the window is for now.
        let main: Button?
        /// Whether Return presses the main one. It looks the same either way.
        let isMainArmed: Bool
        /// Other ways on.
        let others: [Button]
        /// The one that ends it. Escape presses it.
        let closing: Button?

        /// Makes the buttons. Return presses the main one unless `isMainArmed` says that it can't have been read yet.
        public init(
            main: Button? = nil, isMainArmed: Bool = true, others: [Button] = [], closing: Button? = nil
        ) {
            self.main = main
            self.isMainArmed = isMainArmed
            self.others = others
            self.closing = closing
        }
    }

    let headline: String
    let detail: String?
    let notes: Notes?
    let explanation: String?
    let share: Double?
    let buttons: Buttons

    /// Makes a page.
    ///
    /// - Parameters:
    ///   - headline: The sentence at the top.
    ///   - detail: The line under it.
    ///   - notes: What changed, in a list that scrolls when it is long.
    ///   - explanation: What the main button does.
    ///   - share: How much of a download is here, from 0 to 1, or `nil` where there is none or it is not known.
    ///   - buttons: The buttons.
    public init(
        headline: String,
        detail: String? = nil,
        notes: Notes? = nil,
        explanation: String? = nil,
        share: Double? = nil,
        buttons: Buttons
    ) {
        self.headline = headline
        self.detail = detail
        self.notes = notes
        self.explanation = explanation
        self.share = share
        self.buttons = buttons
    }
}
