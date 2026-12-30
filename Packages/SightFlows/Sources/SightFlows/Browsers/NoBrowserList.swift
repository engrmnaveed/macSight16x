// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why there is no list of browsers for now (`BrowserListMaker`). Nothing that connects is to be stored until there is
/// one.
public enum NoBrowserList: Error, Sendable, Hashable, PubliclyLoggable {
    /// The apps that are on the list by the person's hand could not be read, or a new one not be saved.
    case persons(PersonsBrowserRefusal)

    /// macOS names a default browser that cannot be shown to be one app. A list without it would have Sight store where
    /// the person's browser connects, and one with its place could make browsers of other apps.
    case defaultBrowserIsNotOneApp
}
