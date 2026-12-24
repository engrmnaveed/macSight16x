// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What an uninstall deletes besides the app and what Sight recorded, a case for each place (M6-03).
///
/// The list is closed. A later version may add to it and never takes a case off, since somebody can still have the
/// file. A place is where it is named here, so what a person reads is what was tried.
public enum UninstallLeftover: Sendable, Hashable, CaseIterable {
    /// The web cache of Sight's own requests, and the updater's downloads.
    case caches
    /// What macOS keeps for Sight's web requests.
    case webStorage
    /// The cookie file that macOS keeps beside it.
    case cookies
    /// The windows as macOS last saved them.
    case windowState
    /// The settings' file.
    case settings

    /// Where it is in the person's Library folder.
    public var pathInLibrary: String {
        let identifier = SightProduct.appBundleIdentifier
        return switch self {
        case .caches: "Caches/\(identifier)"
        case .webStorage: "HTTPStorages/\(identifier)"
        case .cookies: "HTTPStorages/\(identifier).binarycookies"
        case .windowState: "Saved Application State/\(identifier).savedState"
        case .settings: "Preferences/\(identifier).plist"
        }
    }
}
