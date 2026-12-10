// SPDX-License-Identifier: Apache-2.0

/// Replaces the person's home folder at the start of a path with `~`, so that a pasted report does not carry
/// their account name.
///
/// Only the start of a path is replaced, and only at a folder boundary: `/Users/example2/x` is not under
/// `/Users/example`. A path outside the home folder is shown as it is.
public struct HomeFolder: Sendable, Equatable {
    /// The folders to replace, as UTF-8, longest first.
    private let prefixes: [[UInt8]]

    /// Takes the home folder and any other name for it. A name that is not an absolute path, or is the root
    /// folder, is ignored, since replacing it would hide nothing or everything.
    public init(_ folders: [String]) {
        var seen: Set<[UInt8]> = []
        var kept: [[UInt8]] = []
        for folder in folders {
            var bytes = Array(folder.utf8)
            while bytes.count > 1, bytes.last == Self.slash {
                bytes.removeLast()
            }
            guard bytes.count > 1, bytes.first == Self.slash, seen.insert(bytes).inserted else {
                continue
            }
            kept.append(bytes)
        }
        prefixes = kept.sorted { $0.count > $1.count }
    }

    private static let slash = UInt8(ascii: "/")

    /// The path with its home folder replaced by `~`, or the path itself.
    public func shortened(_ path: String) -> String {
        let bytes = Array(path.utf8)
        for prefix in prefixes where bytes.starts(with: prefix) {
            if bytes.count == prefix.count {
                return "~"
            }
            if bytes[prefix.count] == Self.slash {
                // The folder ends at an ASCII slash, so this is a boundary between characters.
                let rest = path.utf8.index(path.utf8.startIndex, offsetBy: prefix.count)
                return "~" + path[rest...]
            }
        }
        return path
    }
}
