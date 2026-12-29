// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The seam behind which Sight asks macOS about the apps on this Mac, for the list of browsers and for nothing else
/// (docs/engineering/store.md §19).
///
/// Only the app has one that asks macOS. Tests answer with apps they made up, and never read what is installed.
public protocol InstalledApps: Sendable {
    /// The app that opens web links: the person's default browser, or `nil` where macOS names none.
    func defaultBrowser() async -> InstalledApp?

    /// Every copy that macOS knows of an app with this identifier. Any app can claim one, so whoever asks looks at who
    /// signed each.
    func copies(of identifier: ObservedString) async -> [InstalledApp]

    /// Whether there still is an app at a place.
    func isThere(_ place: ObservedString) async -> Bool
}
