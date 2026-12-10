// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The components of an absolute folder path, as bytes, read from text and nothing else: it never touches a disk.
///
/// A path is read only if it names one folder in one way: it starts with `/`, has no NUL, and no empty, `.` or `..`
/// component. Otherwise two spellings could stand for one folder, or one for two, and no spelling is trusted. The
/// components are cut at the byte `/`, never at a character, since a character can join `/` to a mark after it.
/// Untrusted text: it prints as a fixed placeholder.
struct FolderPath: Sendable, Hashable {
    private static let slash = UInt8(ascii: "/")
    private static let dot = UInt8(ascii: ".")

    /// The components, from the top. Empty for `/` itself.
    let components: [[UInt8]]

    /// Reads observed text, or returns `nil` if the text was cut or cannot name a folder.
    init?(_ path: ObservedString) {
        guard !path.isTruncated else { return nil }
        self.init(bytes: Array(path.untrusted.utf8))
    }

    /// Reads a path given as bytes, or returns `nil` if it cannot name a folder.
    init?(bytes: [UInt8]) {
        guard bytes.first == Self.slash, !bytes.contains(0) else { return nil }
        guard bytes.count > 1 else {
            components = []
            return
        }
        var parts: [[UInt8]] = []
        for part in bytes.dropFirst().split(separator: Self.slash, omittingEmptySubsequences: false) {
            guard !part.isEmpty, !part.elementsEqual([Self.dot]), !part.elementsEqual([Self.dot, Self.dot]) else {
                return nil
            }
            parts.append(Array(part))
        }
        components = parts
    }

    /// The text of one component, for display only: the folder's name as it may be shown, or `nil` if nothing readable
    /// is left of it. Never build anything else from it.
    static func displayName(of component: [UInt8]?) -> String? {
        // A slice of text that is valid UTF-8, cut at the ASCII byte `/`, is valid UTF-8: the `nil` cannot happen.
        guard let component, let text = String(bytes: component, encoding: .utf8) else { return nil }
        return ObservedString(text).displayText
    }
}

extension FolderPath: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The path is never printed.
    var description: String {
        "<folder path>"
    }

    /// A fixed placeholder. The path is never printed.
    var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the path.
    var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
