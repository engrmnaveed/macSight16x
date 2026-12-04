// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The app bundle a process's executable is inside, worked out from the executable's path alone.
///
/// Helpers shipped inside an app (`Example.app/Contents/Frameworks/Example Helper.app/…`) belong to the outermost app,
/// so an app's renderers, plug-ins and login items are counted with it. Nothing is read from the bundle: no file is
/// opened and no path is built from the observed one, which is only split at its slash bytes.
public struct AppBundle: Sendable, Codable, Hashable {
    /// The bundle's path, from `/` to the folder whose name ends in `.app`. Untrusted.
    public let path: ObservedString
    /// The bundle folder's name without `.app`, as Finder shows it when extensions are hidden. Untrusted.
    public let name: ObservedString

    /// Makes a bundle from its path and name.
    public init(path: ObservedString, name: ObservedString) {
        self.path = path
        self.name = name
    }

    /// The outermost app bundle on an executable's path, or `nil` when the executable is not inside one.
    ///
    /// A bundle is a folder on the path whose name ends in `.app`, in any mix of upper and lower case, and is longer
    /// than that. The executable's own name is not a folder, so it never counts. A path that was cut short, or that
    /// does not start at `/`, is in no bundle: what was cut could have changed the answer.
    public static func containing(executable path: ObservedString) -> AppBundle? {
        // Bytes, not characters: a slash followed by a combining mark, or after a mark that joins what follows, is
        // one character with the slash inside it, but in the path it is still a slash.
        let bytes = Array(path.untrusted.utf8)
        guard !path.isTruncated, bytes.first == slash else { return nil }
        let folders = bytes.split(separator: slash, omittingEmptySubsequences: false).dropLast()
        guard let folder = folders.first(where: isBundleName),
              let bundlePath = String(validating: bytes[..<folder.endIndex], as: UTF8.self),
              let name = String(validating: folder.dropLast(suffix.count), as: UTF8.self)
        else { return nil }
        // Cut at a slash or before the ASCII `.app`, so both are whole characters and always convert.
        return AppBundle(path: ObservedString(bundlePath), name: ObservedString(name))
    }

    /// `/` in ASCII.
    private static let slash: UInt8 = 0x2F

    /// `.app` in ASCII.
    private static let suffix: [UInt8] = [0x2E, 0x61, 0x70, 0x70]

    /// Whether a folder's name is longer than `.app` and ends in it, compared byte by byte, ignoring ASCII case only.
    private static func isBundleName(_ bytes: ArraySlice<UInt8>) -> Bool {
        guard bytes.count > suffix.count else { return false }
        return zip(bytes.suffix(suffix.count), suffix).allSatisfy { byte, expected in
            byte == expected || (byte >= 0x41 && byte <= 0x5A && byte + 0x20 == expected)
        }
    }
}
