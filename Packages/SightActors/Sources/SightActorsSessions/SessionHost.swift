// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The program a session's root was started from, worked out once at the root's first sight and fixed after that.
///
/// It is for display. It is not an identity: any folder can be named like an app, and two hosts of one name are two
/// hosts. Printing a host never gives a path.
public enum SessionHost: Sendable, Hashable {
    /// The nearest ancestor whose program is inside an app bundle: a terminal, an editor, the app that owns the agent's
    /// terminal. The bundle is a location, never an identity; the signature says who the program claims to be.
    case app(process: ProcessKey, bundle: ObservedString, signing: Observed<SigningIdentity>)

    /// The root's own parent is `launchd`, as a launch agent's would be. A process re-parented before it was first seen
    /// looks the same, so a screen says "may have been started elsewhere" unless the first sighting was the start.
    case launchd

    /// No app is on the chain: the outermost ancestor below `launchd`, such as a terminal multiplexer's server.
    case program(process: ProcessKey, path: Observed<ObservedString>)

    /// The chain is cut before any app, and an app may sit above the cut.
    case notKnown(WalkEnd)

    /// The name to show for the host, or `nil` if there is none: an app by its bundle folder's name
    /// (`appName(ofBundleAt:)`), a program by its file's name. Display only, and untrusted in meaning.
    public var name: String? {
        switch self {
        case let .app(_, bundle, _): Self.appName(ofBundleAt: bundle)
        case let .program(_, path): Self.programName(at: path)
        case .launchd, .notKnown: nil
        }
    }

    /// An app's name: its bundle folder's name without its extension, taken out of the path as text, as the display
    /// function for observed names shows it, or `nil` if the path does not end in a named `.app` folder (in any
    /// letter case) or was cut. No file is opened for it: reading the app's own name or icon is not done here (M2-12).
    ///
    /// Anyone can name a folder like an app, so this says what the folder is called and nothing more.
    public static func appName(ofBundleAt bundle: ObservedString) -> String? {
        guard !bundle.isTruncated else { return nil }
        let folder = lastComponent(of: bundle)
        guard folder.count > extensionLength, folder.suffix(extensionLength).elementsEqual(appExtension, by: sameLetter)
        else { return nil }
        return FolderPath.displayName(of: Array(folder.dropLast(extensionLength)))
    }

    /// A program's name: its file's name, as the display function shows it, or `nil` if the path is not known, was cut
    /// or ends in a slash.
    static func programName(at path: Observed<ObservedString>) -> String? {
        guard case let .known(path) = path, !path.isTruncated else { return nil }
        let file = lastComponent(of: path)
        return file.isEmpty ? nil : FolderPath.displayName(of: file)
    }

    private static let appExtension = Array(".app".utf8)
    private static let extensionLength = appExtension.count

    /// The bytes after the last `/`, or all of them if there is none.
    private static func lastComponent(of path: ObservedString) -> [UInt8] {
        let bytes = Array(path.untrusted.utf8)
        let start = bytes.lastIndex(of: UInt8(ascii: "/")).map { $0 + 1 } ?? 0
        return Array(bytes[start...])
    }

    /// Whether two bytes are the same letter, apart from the case of an ASCII one.
    private static func sameLetter(_ first: UInt8, _ second: UInt8) -> Bool {
        lowercased(first) == lowercased(second)
    }

    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
    }
}
