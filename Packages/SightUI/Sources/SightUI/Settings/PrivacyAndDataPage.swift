// SPDX-License-Identifier: Apache-2.0

/// What the tab for privacy and data shows (E5 as version 1.0 has it; docs/engineering/views.md §20.7), as values and
/// whole sentences. Nothing in it is observed text: an app is named in the list of browsers alone.
public struct PrivacyAndDataPage: Sendable, Hashable {
    /// A row that only says something: a time and what is kept for it, or a request and what it sends.
    public struct Fact: Sendable, Hashable {
        let title: String
        let text: String

        /// Makes the row.
        public init(title: String, text: String) {
            self.title = title
            self.text = text
        }
    }

    /// The card with the times.
    public struct Keeping: Sendable, Hashable {
        let title: String
        let times: [Fact]
        let note: String

        /// Makes the card. `note` stands under it.
        public init(title: String, times: [Fact], note: String) {
            self.title = title
            self.times = times
            self.note = note
        }
    }

    /// A card of one row with a button.
    public struct Act: Sendable, Hashable {
        let title: String
        let name: String
        let caption: String
        let status: String?
        let button: String
        let isEnabled: Bool

        /// Makes the card. `title` stands over it, `name` is the row's, `caption` says what the row is for, and
        /// `status` how it stands now, or `nil` where there is nothing to say.
        public init(title: String, name: String, caption: String, status: String?, button: String, isEnabled: Bool) {
            self.title = title
            self.name = name
            self.caption = caption
            self.status = status
            self.button = button
            self.isEnabled = isEnabled
        }
    }

    /// The card with every request Sight makes.
    public struct Requests: Sendable, Hashable {
        let title: String
        let items: [Fact]
        let ending: String
        let note: String?

        /// Makes the card. `ending` closes the list, and `note` stands under the ending.
        public init(title: String, items: [Fact], ending: String, note: String?) {
            self.title = title
            self.items = items
            self.ending = ending
            self.note = note
        }
    }

    let keeping: Keeping
    let yourData: Act
    let browsers: Act
    let requests: Requests
    let footer: String

    /// Makes the page.
    public init(keeping: Keeping, yourData: Act, browsers: Act, requests: Requests, footer: String) {
        self.keeping = keeping
        self.yourData = yourData
        self.browsers = browsers
        self.requests = requests
        self.footer = footer
    }
}
