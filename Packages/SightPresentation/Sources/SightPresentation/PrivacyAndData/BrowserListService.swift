// SPDX-License-Identifier: Apache-2.0

import Observation
import SightCore
import SightExplain

/// An app the person chose to add to the list of browsers, known and not yet added.
public struct BrowserCandidate: Sendable, Hashable {
    /// Which choice it is. The service that gave it knows what it stands for; the page learns no place and no
    /// signature.
    public let number: Int

    /// What the app calls itself: observed text.
    public let name: ObservedString

    /// Makes a choice.
    public init(number: Int, name: ObservedString) {
        self.number = number
        self.name = name
    }
}

/// What came of choosing an app.
public enum BrowserChoice: Sendable, Hashable {
    /// It can be added.
    case app(BrowserCandidate)
    /// It can't, and why.
    case refused(BrowserListRefusal)
}

/// The one way from Settings to the list of apps treated as browsers (docs/engineering/views.md §20.4).
///
/// Only the app has one that reaches the list. Tests play it, and demo mode is given none, so neither changes it. It
/// is observable: the page shows `browsers` and keeps no copy. An app joins and leaves the list in one order: it is
/// saved first, so a crash after that is made good at the next start; then the connection record is told, and last the
/// pages.
@MainActor
public protocol BrowserListService: AnyObject, Observable {
    /// The list, or `nil` while it is not known. It is kept true while something is still to be cleared, and when the
    /// default browser changes.
    var browsers: [ListedBrowser]? { get }

    /// Whether the list could not be read when it was last tried. `browsers` is then `nil`, never an empty list, and
    /// nothing that connects is stored until it can be read.
    var isUnreadable: Bool { get }

    /// Looks again at the list, and at which browser is the default.
    func refresh() async

    /// Lets the person choose one app and looks at it, or gives `nil` when they chose none. Nothing changes.
    func chooseApp() async -> BrowserChoice?

    /// Closes at once what `chooseApp()` has open, since the list the person chose for is gone. That call then returns;
    /// what it gives is not used.
    func stopChoosing()

    /// Adds an app that was chosen, or gives why nothing changed. One that came to the list meanwhile, as a new default
    /// browser does with no question, gives `.alreadyListed`.
    func add(_ app: BrowserCandidate) async -> BrowserListRefusal?

    /// Takes an app off the list, or gives why nothing changed. The default browser is refused with `.isDefault`,
    /// whatever the page showed when the person was asked. One that is gone from the list by then is no fault.
    func remove(_ id: ListedBrowser.ID) async -> BrowserListRefusal?
}
