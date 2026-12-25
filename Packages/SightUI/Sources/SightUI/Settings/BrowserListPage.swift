// SPDX-License-Identifier: Apache-2.0

/// What the sheet with the apps treated as browsers shows (docs/engineering/views.md §20.7), as values and whole
/// sentences. An app's name and its place are observed text, so each comes with where its name stands in it.
public struct BrowserListPage: Sendable, Hashable {
    /// One app.
    public struct Row: Sendable, Hashable, Identifiable {
        /// Which one it is. It means nothing outside the list that gave it.
        public let id: Int64

        let name: ActivityCellText
        let reason: String
        let note: String?
        let place: ActivityCellText?
        let canRemove: Bool

        /// Makes the row.
        ///
        /// - Parameters:
        ///   - id: Which one it is.
        ///   - name: What the app is called, in the style for a body.
        ///   - reason: Why it is on the list.
        ///   - note: What is still to be done for it, or `nil` where there is nothing to say.
        ///   - place: Where the app is, in the style for small data, where another row shows the same name.
        ///   - canRemove: Whether the row has a button that takes the app off.
        public init(
            id: Int64, name: ActivityCellText, reason: String, note: String?, place: ActivityCellText?, canRemove: Bool
        ) {
            self.id = id
            self.name = name
            self.reason = reason
            self.note = note
            self.place = place
            self.canRemove = canRemove
        }
    }

    /// The names of the sheet's buttons.
    public struct Buttons: Sendable, Hashable {
        let add: String
        let remove: String
        let done: String

        /// Makes the names. `remove` stands in each row that has the button.
        public init(add: String, remove: String, done: String) {
            self.add = add
            self.remove = remove
            self.done = done
        }
    }

    /// What is said beside the buttons.
    public enum Line: Sendable, Hashable {
        /// Why nothing on the list can be changed.
        case always(String)
        /// Why the last change did not happen, in the style for a caption. VoiceOver goes to it.
        case refusal(ActivityCellText)
    }

    let title: String
    let caption: String
    let rows: [Row]
    let line: Line?
    let buttons: Buttons
    let canChange: Bool
    let question: SettingsQuestion?

    /// Makes the page.
    ///
    /// - Parameters:
    ///   - title: The sheet's title.
    ///   - caption: What being on the list means.
    ///   - rows: The apps, in the order shown.
    ///   - line: What is said beside the buttons, or `nil` where there is nothing to say.
    ///   - buttons: The names of the buttons.
    ///   - canChange: Whether an app can be added or taken off now.
    ///   - question: The question that takes the list's place while it is asked.
    public init(
        title: String,
        caption: String,
        rows: [Row],
        line: Line?,
        buttons: Buttons,
        canChange: Bool,
        question: SettingsQuestion?
    ) {
        self.title = title
        self.caption = caption
        self.rows = rows
        self.line = line
        self.buttons = buttons
        self.canChange = canChange
        self.question = question
    }
}
