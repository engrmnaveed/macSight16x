// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The seam behind which Sight asks macOS about the apps on this Mac, for the list of browsers and for nothing else
/// (docs/engineering/store.md §19).
///
/// Only the app has one that asks macOS. Tests answer with apps they made up, and never read what is installed.
public protocol InstalledApps: Sendable {
    /// The app that opens web links: the person's default browser.
    func defaultBrowser() async -> DefaultBrowser

    /// Every copy that macOS knows of an app with this identifier. Any app can claim one, so whoever asks looks at who
    /// signed each.
    func copies(of identifier: ObservedString) async -> [InstalledApp]

    /// The app that is at a place now: with that place, or with the one that a link leads to, be it the app that has
    /// become one or a folder above it. It need not be the app that was there before. One that cannot be read has its
    /// place and no signature. `nil` where there is no app any more.
    func currentApp(at place: ObservedString) async -> InstalledApp?
}
