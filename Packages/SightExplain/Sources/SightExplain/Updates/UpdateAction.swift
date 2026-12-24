// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a person can press about an update, in Settings, the menus, Glance and the update window.
public enum UpdateAction: Sendable, Hashable, CaseIterable {
    /// Asks for a newer version, and answers in the row it stands in.
    case checkNow
    /// Opens the update window, which asks afresh. The menus' lines do the same in their own words.
    case update
    /// Fetches the new version, puts it in the place of this one, and opens Sight again.
    case updateAndReopen
    /// Leaves the new version for later.
    case notNow
    /// Closes the window while it asks, or stops fetching the new version.
    case cancel
    /// Asks afresh after something went wrong.
    case tryAgain
    /// Opens the page that new versions are downloaded from, in the browser.
    case openDownloadPage
    /// Closes the update window.
    case close

    /// The words on the button.
    public var title: String {
        switch self {
        case .checkNow:
            String(localized: "Check now", comment: "Button in Settings that asks for a newer version of the app (E1).")
        case .update:
            String(localized: "Update…", comment: "Button that opens the window about a newer version of the app.")
        case .updateAndReopen:
            String(
                localized: "Update and reopen",
                comment: "Button that downloads and installs the newer version, and opens the app again."
            )
        case .notNow:
            String(localized: "Not now", comment: "Button that leaves the newer version for later.")
        case .cancel:
            String(
                localized: "Cancel",
                comment: "Button in the update window while it asks for a newer version, or downloads one."
            )
        case .tryAgain:
            String(localized: "Try again", comment: "Button that asks for a newer version again after a fault.")
        case .openDownloadPage:
            String(
                localized: "Open the download page",
                comment: "Button that opens the page with the app's versions in the browser."
            )
        case .close:
            String(localized: "Close", comment: "Button that closes the update window.")
        }
    }
}
