// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension UpdateText {
    /// That a newer version is out which this copy can't take, and what it needs where that is known, in Settings and
    /// the window. It stands in the place of "Up to date." and "No newer version was found.", which are not true then.
    static func outOfReach(
        _ release: UpdateRelease, _ obstacle: UpdateObstacle, over running: UpdateRelease
    ) -> String {
        let name = name(release, beside: running)
        switch obstacle {
        case let .needsNewerMacOS(from: first?):
            return String(
                localized: "Version \(name) needs macOS \(first.asFirst) or later.",
                comment: "A newer version of the app is out. The arguments are that version, and a version of macOS."
            )
        case .needsNewerMacOS(from: nil):
            return String(
                localized: "Version \(name) needs a newer version of macOS.",
                comment: "A newer version of the app is out, and does not run on this Mac's macOS."
            )
        case let .needsOlderMacOS(upTo: last?):
            return String(
                localized: "Version \(name) needs macOS \(last.asLast) or earlier.",
                comment: "A newer version of the app is out. The arguments are that version, and a version of macOS."
            )
        case .needsOlderMacOS(upTo: nil):
            return String(
                localized: "Version \(name) needs an older version of macOS.",
                comment: "A newer version of the app is out, and does not run on a macOS as new as this Mac's."
            )
        case .needsAppleSilicon:
            return String(
                localized: "Version \(name) needs a Mac with Apple silicon.",
                comment: "A newer version of the app is out. The argument is that version."
            )
        case .notSaid:
            return String(
                localized: "Version \(name) is available, but Sight can't install it by itself.",
                comment: "A newer version of the app is out, and it is not known why it was not offered."
            )
        }
    }
}
