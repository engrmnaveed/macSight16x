// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// An app Sight treats as a browser, as Settings needs it (M6-16): what it is connected to is not kept.
///
/// What Sight knows it by, its bundle and its signature, is not here. A place is here only to be shown.
public struct ListedBrowser: Sendable, Hashable, Identifiable {
    /// Which one it is on the list. It means nothing outside the list that gave it.
    public struct Key: Sendable, Hashable {
        /// The number it was made from, for a view that knows its rows by a number.
        public let number: Int64

        /// Makes an identity from a number that no other one on the list has.
        public init(_ number: Int64) {
            self.number = number
        }
    }

    /// What it is called.
    public enum Name: Sendable, Hashable {
        /// A browser of Sight's own list, known by its signature, by the name the list gives it.
        case known(BrowserEntry)
        /// Any other app, by the name it gives itself: observed text. One that calls itself as a browser of Sight's own
        /// list is called is not taken for it.
        case app(ObservedString)
        /// What shows web pages inside other apps with macOS's own web engine, which has no name a person knows.
        case webPages

        /// What an entry of Sight's own list is called.
        public init(_ entry: BrowserEntry) {
            self = switch entry.kind {
            case .browser: .known(entry)
            case .webViews: .webPages
            }
        }
    }

    /// Why it is on the list. An app has the first that is true of it.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// It is on the list Sight comes with.
        case ownList
        /// It is the Mac's default browser now.
        case isDefault
        /// It was the default browser, and stays until the person takes it off.
        case wasDefault
        /// The person added it.
        case added
    }

    /// How far Sight is with clearing what it kept of the app before it came to the list.
    public enum Clearing: Sendable, Hashable {
        /// It is being cleared.
        case underWay
        /// The disk needs this many bytes free first, where Sight knows how many. It is tried again.
        case noRoom(needed: Int64?)
        /// It could not be cleared for another reason. It is tried again within the hour.
        case waiting
    }

    /// Which one it is on the list.
    public let id: Key

    /// What it is called.
    public let name: Name

    /// Why it is on the list.
    public let reason: Reason

    /// What is still to be cleared, or `nil` where nothing is.
    public let clearing: Clearing?

    /// Where the app is, for telling two of one name apart, or `nil` where Sight has no place for it.
    public let place: ObservedString?

    /// Whether the app is no longer where it was when it came to the list.
    public let isMissing: Bool

    /// Whether the person can take it off. The default browser would be back at once, and what Sight comes with is not
    /// the person's to change.
    public var canRemove: Bool {
        switch (name, reason) {
        case (.known, _), (.webPages, _), (_, .ownList), (_, .isDefault): false
        case (.app, .wasDefault), (.app, .added): true
        }
    }

    /// Makes an entry of the list.
    public init(
        id: Key,
        name: Name,
        reason: Reason,
        clearing: Clearing? = nil,
        place: ObservedString? = nil,
        isMissing: Bool = false
    ) {
        self.id = id
        self.name = name
        self.reason = reason
        self.clearing = clearing
        self.place = place
        self.isMissing = isMissing
    }
}
