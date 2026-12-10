// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

public extension HostApp {
    /// The name to show for the host, or `nil` if there is none: an app by its bundle folder's name, a program by its
    /// file's name, as the display function for observed names shows it.
    ///
    /// Display only, and untrusted in meaning: anyone can name a folder like an app, so this says what the folder is
    /// called and nothing more. The raw name is the core's `appName`, which can be `.` or `..` or hold control
    /// characters; it is never used to build a path, and no file is opened for it (reading an app's own name or icon is
    /// decided with the Agents screen, M2-12). A path that was cut gives no name, since the name may be cut with it.
    var displayName: String? {
        switch self {
        case let .app(_, bundlePath):
            bundlePath.isTruncated ? nil : appName?.displayText
        case let .program(process):
            Self.fileName(of: process.executablePath)
        case .launchd, .notKnown:
            nil
        }
    }

    /// A program's name: its file's name, as the display function shows it, or `nil` if the path is not known, was cut
    /// or ends in a slash. The file's name is cut at the byte `/`, never at a character.
    private static func fileName(of path: Observed<ObservedString>) -> String? {
        guard case let .known(path) = path, !path.isTruncated else { return nil }
        let bytes = Array(path.untrusted.utf8)
        let start = bytes.lastIndex(of: UInt8(ascii: "/")).map { $0 + 1 } ?? 0
        guard start < bytes.count else { return nil }
        return FolderPath.displayName(of: Array(bytes[start...]))
    }
}
