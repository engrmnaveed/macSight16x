// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain

/// The apps that demo mode's Settings shows as treated as browsers (docs/engineering/views.md §20.4).
///
/// They are the browsers that Sight's own list is to come with, by name alone: nothing here knows one of them by a
/// signature or a place, and none is said to be on the Mac that shows them.
public enum DemoBrowsers {
    /// The list, in the order it is shown.
    public static let list = [
        "Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave", "Arc", "Opera",
    ].enumerated().map { place, name in
        ListedBrowser(id: ListedBrowser.Key(Int64(place + 1)), name: .app(ObservedString(name)), reason: .ownList)
    }
}
