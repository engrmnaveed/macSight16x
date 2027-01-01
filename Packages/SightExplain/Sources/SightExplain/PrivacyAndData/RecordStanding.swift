// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How what Sight recorded stands, as far as deleting all of it goes (M6-16).
public enum RecordStanding: Sendable, Hashable {
    /// It is being opened.
    case opening
    /// It could not be opened.
    case notOpen
    /// Another copy was already open.
    case anotherCopy
    /// It is open. `deleted` is when the person last deleted everything, or `nil` if they never did, and `leftovers`
    /// says that copies of something deleted may still be in Sight's files. The two have nothing to do with each other:
    /// the copies can be of what the person deleted then, of an app's past, or of what went past its time.
    case open(deleted: Date?, leftovers: Leftovers?)

    /// Why copies of something deleted may still be in Sight's files.
    public enum Leftovers: Sendable, Hashable, CaseIterable {
        /// They are being cleared, or their turn comes within minutes.
        case clearing
        /// The disk has too little free space to clear them. It is tried again.
        case noRoom
        /// They could not be cleared for another reason. It is tried again.
        case waiting
    }
}
