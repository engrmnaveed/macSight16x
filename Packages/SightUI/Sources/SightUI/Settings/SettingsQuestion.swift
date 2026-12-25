// SPDX-License-Identifier: Apache-2.0

/// What a sheet of Settings asks before something is done (docs/engineering/views.md §20.7), as whole sentences.
public struct SettingsQuestion: Sendable, Hashable, Identifiable {
    /// What is asked about.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// Deleting everything that was recorded.
        case deletingEverything
        /// Adding an app to the list of browsers.
        case addingABrowser
        /// Taking an app off that list.
        case removingABrowser
    }

    /// What is asked about.
    public let id: Kind

    let title: ActivityCellText
    let lines: [String]
    let confirm: String
    let cancel: String

    /// Makes the question.
    ///
    /// - Parameters:
    ///   - id: What is asked about.
    ///   - title: The question, with the name of an app where it has one, in the style for a heading.
    ///   - lines: What follows from a yes, a line each.
    ///   - confirm: The button that does it.
    ///   - cancel: The button that changes nothing.
    public init(_ id: Kind, title: ActivityCellText, lines: [String], confirm: String, cancel: String) {
        self.id = id
        self.title = title
        self.lines = lines
        self.confirm = confirm
        self.cancel = cancel
    }
}
