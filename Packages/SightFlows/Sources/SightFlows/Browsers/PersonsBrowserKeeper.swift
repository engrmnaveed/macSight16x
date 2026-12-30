// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Where the apps are kept that are on the list of browsers by the person's hand (docs/engineering/store.md §19). The
/// store has the one that lasts.
public protocol PersonsBrowserKeeper: Sendable {
    /// Every app, in the order they came to the list. One that cannot be read fails the whole.
    func browsers() async throws(PersonsBrowserRefusal) -> [PersonsBrowser]

    /// Keeps an app on the list, and gives it as it is kept. One that is there already stays there for the reason it
    /// has.
    @discardableResult
    func keep(_ app: BrowserApp, as ground: PersonsBrowser.Ground) async throws(PersonsBrowserRefusal) -> PersonsBrowser

    /// Teaches an app that is kept without a signature who signs it, from the app that is at its place now, and gives
    /// it as it is kept from then on. It gives `nil` where it taught nothing: the app has a signature by now or was
    /// taken off, or the one that is given is at another place, has no checked signature, or is kept there itself. It
    /// never puts an app on the list, as keeping one does, and leaves it the name that it is kept with.
    func learn(_ app: BrowserApp, for id: PersonsBrowserID) async throws(PersonsBrowserRefusal) -> PersonsBrowser?

    /// The number of the last list of Sight's own that was used, or `nil` before the first.
    func ownListUsed() async throws(PersonsBrowserRefusal) -> Int?

    /// Notes the number of the list of Sight's own that is in use from now on.
    func noteOwnList(_ sequence: Int) async throws(PersonsBrowserRefusal)
}

/// Why the store of the person's browsers did not do what it was asked. Nothing is half done.
public enum PersonsBrowserRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// The database is closed.
    case notOpen
    /// The apps could not be read. It never stands for an empty list.
    case notRead
    /// Nothing was kept of the change.
    case notWritten
    /// The person has added as many apps as they may.
    case tooMany
}
