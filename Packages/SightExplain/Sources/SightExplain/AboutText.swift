// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of the About panel (M1-27): the menu item that opens it and what its build field says.
///
/// The panel is the system's standard one. Its version line reads "Version 0.0.1 (1)", and the text this type makes
/// replaces the part in parentheses, so a build made from a known commit reads "Version 0.0.1 (1, 1371ed8)".
public enum AboutText {
    /// The menu item that opens the About panel, the same words as the system's own item for an app.
    public static let menuItem = String(
        localized: "About \(SightProduct.name)",
        comment: "Menu item that opens the About panel. The argument is the product name."
    )

    /// The words after the commit when the build was made from a checkout with uncommitted changes to tracked files.
    ///
    /// Proposed wording: not yet in the copy guide (M1-27 asks for it to be added there).
    static let localChanges = String(
        localized: "with local changes",
        comment: "About panel build field, after the commit: the app was built from files that differ from that commit."
    )

    /// The text for the About panel's build field, or `nil` when the panel should read as it does without one.
    ///
    /// `buildNumber` is the bundle's build number. `recordedCommit` and `recordedModified` are the two values a build
    /// records in the app's Info.plist; a file anyone can edit, so they are untrusted. The commit counts only when it
    /// is 7 to 40 characters, all of `0-9` and `a-f`: anything else, an empty text, an unexpanded `$(…)`, control or
    /// direction characters included, counts as not recorded, and the result is `nil`. The modified flag counts only
    /// when it is exactly `1` and a commit is shown. The build number is shown only when it is up to 32 digits and
    /// points; a value of another shape is left out and the commit still shows. It is an identifier, not a quantity,
    /// so it does not go through a number formatter.
    public static func buildField(buildNumber: String?, recordedCommit: String?, recordedModified: String?) -> String? {
        guard let commit = recordedCommit, isCommit(commit) else { return nil }
        var parts: [String] = []
        if let buildNumber, isBuildNumber(buildNumber) {
            parts.append(buildNumber)
        }
        parts.append(commit)
        if recordedModified == "1" {
            parts.append(localChanges)
        }
        return parts.joined(separator: ", ")
    }

    // MARK: - Shapes

    /// The shortest and longest commit text shown: git's shortest abbreviation a build records, and a full SHA-1.
    private static let commitLengths = 7 ... 40

    /// The longest build number shown.
    private static let longestBuildNumber = 32

    /// Whether a text is 7 to 40 characters, each one of `0-9` and `a-f` (ASCII lower case, nothing else).
    private static func isCommit(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard commitLengths.contains(scalars.count) else { return false }
        return scalars.allSatisfy { scalar in
            (0x30 ... 0x39).contains(scalar.value) || (0x61 ... 0x66).contains(scalar.value)
        }
    }

    /// Whether a text is 1 to 32 characters, each one an ASCII digit or a point.
    private static func isBuildNumber(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard (1 ... longestBuildNumber).contains(scalars.count) else { return false }
        return scalars.allSatisfy { scalar in
            (0x30 ... 0x39).contains(scalar.value) || scalar.value == 0x2E
        }
    }
}
