// SPDX-License-Identifier: Apache-2.0

import SightUI

public extension HoldPromptFeed {
    /// What stands in the window.
    enum Shown: Sendable, Hashable {
        /// The prompt of a hold that waits.
        case hold(HoldPromptContent, HoldPromptState)
        /// What became of a hold that has ended, or of a change an answer made.
        case notice(ActivityCellText)
    }
}

extension HoldPromptFeed.Shown {
    var isHold: Bool {
        switch self {
        case .hold: true
        case .notice: false
        }
    }
}

extension HoldPromptFeed.Shown: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        isHold ? "hold prompt" : "hold notice"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
