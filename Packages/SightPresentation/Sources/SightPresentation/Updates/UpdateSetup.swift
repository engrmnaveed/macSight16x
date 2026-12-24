// SPDX-License-Identifier: Apache-2.0

import SightExplain

/// What a copy of Sight is and where it runs, as far as updates go. It is read once, when the app is opened.
///
/// An app whose own version or build number cannot be read has no setup, and so no model and no updater.
public struct UpdateSetup: Sendable, Hashable {
    /// How the app was opened.
    public enum Launch: Sendable, Hashable, CaseIterable {
        /// By a person, to be used.
        case live
        /// In demo mode, which shows samples and does nothing outside the app.
        case demo
        /// By a test.
        case tests
    }

    /// How the app was opened.
    public let launch: Launch

    /// The release that runs, from the app's own Info.plist.
    public let running: UpdateRelease

    /// Whether the app was built with both the address of the list of versions and the key to check it with. Only a
    /// release is.
    public let hasAddressAndKey: Bool

    /// Whether the app stands where it can be replaced: not on its disk image, and not in the read-only place where
    /// macOS can run an app that was downloaded and not moved. The first run and the login switch ask the same.
    public let isInApplications: Bool

    /// The macOS it runs on. A newer one comes with a restart of the Mac, so it holds for as long as the app runs.
    public let macOS: UpdateMacOS

    /// Makes the setup from what the app read.
    public init(
        launch: Launch, running: UpdateRelease, hasAddressAndKey: Bool, isInApplications: Bool, macOS: UpdateMacOS
    ) {
        self.launch = launch
        self.running = running
        self.hasAddressAndKey = hasAddressAndKey
        self.isInApplications = isInApplications
        self.macOS = macOS
    }

    /// Why this copy cannot be updated from inside, or `nil` when it can.
    public var limit: UpdateLimit? {
        guard hasAddressAndKey else { return .builtFromSource }
        return isInApplications ? nil : .notInApplications
    }

    /// Whether this copy may ever ask for updates: opened by a person, and with no limit.
    public var mayAsk: Bool {
        launch == .live && limit == nil
    }
}
