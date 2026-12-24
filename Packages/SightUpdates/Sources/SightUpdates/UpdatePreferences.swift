// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The values that the library reads from the app's preferences before the app's own file.
///
/// Any program of the person's can write there. Sight has a setting for one of them alone, whether it checks by itself.
/// None of the others may be there: not how often it asks, not that it sends facts about the Mac or fetches by itself,
/// and not a version to skip, which would keep an update from being found.
enum UpdatePreferences {
    /// Whether the app checks by itself. The one value that the person sets.
    static let isAutomatic = "SUEnableAutomaticChecks"

    /// Where the library would keep a version that is not to be offered again. Sight never offers to skip one.
    static let skipped = ["SUSkippedVersion", "SUSkippedMajorVersion", "SUSkippedMajorSubreleaseVersion"]

    /// What takes the place of the app's own value, with what it has to be.
    private static let fixed: [String: any Sendable] = [
        "SUScheduledCheckInterval": 86400,
        "SUSendProfileInfo": false,
        "SUAutomaticallyUpdate": false,
    ]

    /// Takes them all away. A value that still shows through comes from further up, such as the preferences of every
    /// app of this account, and is covered with the right one. Two are not covered: an address there is never asked
    /// for (`UpdateConversation.feedURLString`), and a version to skip there does not hide it from "Check now".
    static func clean(_ defaults: UserDefaults) {
        for key in skipped + ["SUFeedURL"] {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in fixed {
            defaults.removeObject(forKey: key)
            if defaults.object(forKey: key) != nil {
                defaults.set(value, forKey: key)
            }
        }
    }
}
