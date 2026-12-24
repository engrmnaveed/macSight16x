// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPresentation

/// The values that the library reads from the app's preferences before the app's own file.
///
/// Any program of the person's can write there. Sight has a setting for one of them alone, whether it checks by itself.
/// None of the others may be there: not how often it asks, not that it sends facts about the Mac or fetches by itself,
/// and not a version to skip, which would keep an update from being found.
@MainActor
enum UpdatePreferences {
    /// Whether the app checks by itself. The one value that the person sets.
    static let isAutomatic = "SUEnableAutomaticChecks"

    /// Where the library would keep a version that is not to be offered again. Sight never offers to skip one.
    static let skipped = ["SUSkippedVersion", "SUSkippedMajorVersion", "SUSkippedMajorSubreleaseVersion"]

    /// What has to stand there: a check once a day, no facts about the Mac, and nothing fetched by itself.
    private static let fixed: [String: SettingValue] = [
        "SUScheduledCheckInterval": .number(86400),
        "SUSendProfileInfo": .number(0),
        "SUAutomaticallyUpdate": .number(0),
    ]

    /// Puts what has to stand there in its place, and takes the rest away.
    ///
    /// A value can also come from further up, such as the preferences of every app of this account, and nothing here
    /// can take that away. The app's own stands before it, so it never gets through. Two have none to stand before
    /// them: an address there is never asked for (`UpdateConversation.feedURLString`), and a version to skip there does
    /// not hide it from "Check now".
    static func clean(_ storage: any SettingsStorage) {
        for key in skipped + ["SUFeedURL"] {
            storage.keep(nil, forKey: key)
        }
        for (key, value) in fixed where storage.setting(forKey: key) != value {
            storage.keep(value, forKey: key)
        }
    }

    /// The person's choice as it was kept, or `nil` where there is none. It is read as the library reads it. A text is
    /// what `defaults write` and an argument at the start of the app leave, and is a yes where Foundation says so.
    static func isOn(_ value: SettingValue?) -> Bool? {
        switch value {
        case let .number(number): number != 0
        case let .text(text): (text as NSString).boolValue
        case .texts, nil: nil
        }
    }
}
