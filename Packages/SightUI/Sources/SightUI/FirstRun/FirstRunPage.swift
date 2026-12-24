// SPDX-License-Identifier: Apache-2.0

/// One screen of the first run as it is drawn (D1, D2 and D6, and one of 1.0's own): every word on it, and which it is.
///
/// The words are composed outside `SightUI` (`FirstRunWords` in `SightExplain`), so the view has none of its own.
public struct FirstRunPage: Sendable, Hashable {
    /// Which screen it is, which decides how it is laid out and what picture it has.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// The mark and the name over the words (D1).
        case welcome
        /// The words beside Glance's vitals (D2).
        case vitals
        /// The words over what Sight doesn't show (M6-15).
        case connections
        /// The words over the meter with its rows named, and the choices (D6).
        case menuBar
    }

    /// What Sight doesn't show.
    public struct List: Sendable, Hashable {
        let heading: String
        let lines: [String]

        /// Makes a list from its heading and its lines.
        public init(heading: String, lines: [String]) {
            self.heading = heading
            self.lines = lines
        }
    }

    /// The names of the meter's rows.
    public struct MeterRows: Sendable, Hashable {
        let label: String
        let names: [String]

        /// Makes the names, from the top row, with what VoiceOver says before them.
        public init(label: String, names: [String]) {
            self.label = label
            self.names = names
        }
    }

    /// The window's buttons.
    public struct Buttons: Sendable, Hashable {
        let back: String?
        let forward: String

        /// Makes the button that goes back, where there is a screen to go back to, and the one that goes on.
        public init(back: String?, forward: String) {
            self.back = back
            self.forward = forward
        }
    }

    /// Which screen it is among all of them.
    public struct Step: Sendable, Hashable {
        let number: Int
        let count: Int
        let spoken: String

        /// Makes a step, counted from 1, with what VoiceOver says of it.
        public init(number: Int, count: Int, spoken: String) {
            self.number = number
            self.count = count
            self.spoken = spoken
        }
    }

    let kind: Kind
    let title: String
    let paragraphs: [String]
    let list: List?
    let meterRows: MeterRows?
    let insteadOfChoices: String?
    let notes: [String]
    let buttons: Buttons
    let step: Step
    let notice: String?

    /// Makes a screen.
    ///
    /// - Parameters:
    ///   - paragraphs: the sentences under the title.
    ///   - list: what Sight doesn't show, on the screen that says it.
    ///   - meterRows: the names of the meter's rows, on the screen that shows it enlarged.
    ///   - insteadOfChoices: a line in the place of the choices, where there are none to make.
    ///   - notes: the small lines at the foot.
    ///   - notice: a line beside the steps on every screen, such as demo mode's.
    public init(
        kind: Kind,
        title: String,
        paragraphs: [String],
        list: List? = nil,
        meterRows: MeterRows? = nil,
        insteadOfChoices: String? = nil,
        notes: [String] = [],
        buttons: Buttons,
        step: Step,
        notice: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.paragraphs = paragraphs
        self.list = list
        self.meterRows = meterRows
        self.insteadOfChoices = insteadOfChoices
        self.notes = notes
        self.buttons = buttons
        self.step = step
        self.notice = notice
    }
}
