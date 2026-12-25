// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Bursts that share one line at 1×, by `ConnectionTimeline.sharing`, because nothing but their addresses would tell
/// their lines apart.
public struct SharedLine: Sendable {
    /// Which of a day's lines it is, whatever joins it: no other line of the day has the key, and the line keeps it
    /// while connections come and go, where its first burst is another once an older connection is over.
    public struct Key: Sendable, Hashable {
        private let share: LineShare
        /// Its place among the lines of one share, by when each began. There is more than one only where the bursts of
        /// one program name it differently.
        private let part: Int
        /// The first burst of a line of connections not seen lately, whose words say anew each minute when that was.
        private let first: BurstID?

        init(_ share: LineShare, part: Int, first: BurstID) {
            let isUnseen = share.state.isLastSeen
            self.share = isUnseen ? LineShare(who: share.who, place: share.place, state: .lastSeen("")) : share
            self.part = part
            self.first = isUnseen ? first : nil
        }
    }

    /// Which line it is.
    public let key: Key

    /// The bursts, in the order they were first seen in.
    public let bursts: [Burst]
}

extension SharedLine: PlaceholderPrinting {
    /// A fixed placeholder. The names and the addresses are never printed.
    public static let placeholder = "<shared line>"
}

extension SharedLine.Key: PlaceholderPrinting {
    /// A fixed placeholder. A tool's name in it is never printed.
    public static let placeholder = "<shared line key>"
}
