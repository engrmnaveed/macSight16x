// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The list of browsers as it was made for this Mac, with what a page needs to show it (`BrowserListMaker`).
public struct MadeBrowserList: Sendable {
    /// Why an app is on the list that is not on Sight's own.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// It is the default browser now.
        case isDefault
        /// It was once.
        case wasDefault
        /// The person added it.
        case added
    }

    /// An app that is on the list without being on Sight's own.
    public struct App: Sendable, Hashable, Identifiable {
        /// Which one it is, as the store keeps it.
        public let id: PersonsBrowserID

        /// The app as it is kept.
        public let app: BrowserApp

        /// Why it is there.
        public let reason: Reason

        /// Whether no app is at its place any more, nor where a link there leads.
        public let isMissing: Bool

        /// Whether it came to the list as this one was made, as a new default browser does. What was stored of where it
        /// connected is then still to be cleared.
        public let isNew: Bool
    }

    /// The agents and the signatures that the list goes with. What recognizes agents comes from here.
    public let pair: AgentsAndBrowsers

    /// The list, for the pipeline and for whoever reads a stored day.
    public let list: BrowserList

    /// The entries of Sight's own list.
    public let entries: [BrowserEntry]

    /// The other apps, in the order they came to the list.
    public let apps: [App]

    /// The number of the list of Sight's own that was used before, where this one has a later one, and `nil` otherwise.
    ///
    /// The later one can hold browsers that the earlier did not, and the store clears by a list as soon as it is given
    /// one, for good. So whoever gets a number here shows the person what is new before the store is given the list.
    /// Once the store has cleared by it, they call `BrowserListMaker.noteOwnListUsed()`. Until then each list that is
    /// made has the number.
    public let earlierOwnList: Int?

    /// A check of an app on this list ran out of time or room. The list can be used now and made again later.
    public internal(set) var hadLimitedCheck = false
}

extension MadeBrowserList: RedactedPrinting {
    /// A fixed placeholder. Nothing of this Mac's apps is ever printed.
    public static let placeholder = "<made list of browsers>"
}

extension MadeBrowserList.App: RedactedPrinting {
    /// A fixed placeholder. Nothing of the app is ever printed.
    public static let placeholder = "<app on the list of browsers>"
}
