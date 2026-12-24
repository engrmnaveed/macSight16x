// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What Sight is doing between the question and the end of an uninstall, while its window still stands (M6-03).
///
/// Nothing is removed yet in either, so both can be cancelled. What comes after them is over in seconds, and has no
/// window to be said in.
public enum UninstallProgress: Sendable, Hashable, CaseIterable {
    /// An update is being cancelled, which can take half a minute.
    case cancellingUpdate
    /// A deletion the person asked for earlier is being finished in the file they keep.
    case finishingEarlierDeletion

    /// What the person reads meanwhile.
    public var text: String {
        switch self {
        case .cancellingUpdate:
            String(
                localized: "Cancelling the update…",
                comment: "While uninstalling: an app update that was under way is being cancelled."
            )
        case .finishingEarlierDeletion:
            String(
                localized: "Finishing what you deleted earlier. This can take a few minutes.",
                comment: "While uninstalling: data the person deleted before is being cleared from the file they keep."
            )
        }
    }
}
