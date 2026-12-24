// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Why "Delete everything" deleted nothing (M6-16). All that Sight recorded is there still.
public enum EraseFailure: Sendable, Hashable, CaseIterable {
    /// The disk has too little free space to change the record.
    case noRoom
    /// Any other reason.
    case other

    /// What the row says, with what the person can do.
    public var text: String {
        switch self {
        case .noRoom: Words.noRoom
        case .other: Words.other
        }
    }
}

private enum Words {
    static let noRoom = String(
        localized: """
        Nothing was deleted: the disk needs more free space for that. Free some space, then try once more.
        """,
        comment: """
        Settings, Privacy and data: deleting all the app recorded failed for lack of disk space, and everything is \
        still there.
        """
    )
    static let other = String(
        localized: """
        Nothing was deleted: Sight couldn't change its record. Quit Sight, open it again, then try once more.
        """,
        comment: "Settings, Privacy and data: deleting all the app recorded failed, and everything is still there."
    )
}
