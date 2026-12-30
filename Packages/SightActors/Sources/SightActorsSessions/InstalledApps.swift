// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The seam behind which Sight asks macOS about the apps on this Mac, for the list of browsers and for nothing else
/// (docs/engineering/store.md §19).
///
/// Only the app has one that asks macOS. Tests answer with apps they made up, and never read what is installed.
public protocol InstalledApps: Sendable {
    /// The app that opens web links: the person's default browser, or `nil` where macOS names none, and only then. One
    /// that macOS names and that cannot be read is given at its place, with no signature.
    func defaultBrowser() async -> InstalledApp?

    /// Every copy that macOS knows of an app with this identifier. Any app can claim one, so whoever asks looks at who
    /// signed each.
    func copies(of identifier: ObservedString) async -> [InstalledApp]

    /// Where the app at a place is now: the same place, or the one that a link leads to, be it the app that has become
    /// one or a folder above it. `nil` where there is no app any more.
    func currentPlace(of place: ObservedString) async -> ObservedString?
}
