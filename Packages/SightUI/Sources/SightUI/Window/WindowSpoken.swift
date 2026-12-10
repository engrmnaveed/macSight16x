// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What VoiceOver reads for the parts of the shell, so each is pinned by a test that calls it (`WindowTextTests`).
enum WindowSpoken {
    /// The depth dial's name.
    static let depthDial = WindowText.depth

    /// The range control's name.
    static let rangeControl = WindowText.range

    /// A segment of a segmented control: its name, and its help tag as a hint when it has one.
    static func segment(_ name: String, help: String?) -> SpokenElement {
        SpokenElement(label: name, hint: help)
    }

    /// The back button: "Back to System".
    static func back(to title: String) -> SpokenElement {
        SpokenElement(label: WindowText.back(to: title))
    }

    /// The title as one heading, with the subtitle as its value when there is one.
    static func title(_ title: String, subtitle: String?) -> SpokenElement {
        SpokenElement(label: title, value: subtitle ?? "")
    }
}

/// The keys the shell answers.
@MainActor
enum WindowKeys {
    /// Back, as across macOS: Command-[.
    static let back = KeyboardShortcut("[", modifiers: .command)
}
