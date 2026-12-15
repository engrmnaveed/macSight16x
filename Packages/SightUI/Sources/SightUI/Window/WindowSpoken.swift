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
public enum WindowKeys {
    /// Back, as across macOS: Command-[.
    static let back = KeyboardShortcut("[", modifiers: .command)

    /// One step deeper, as "zoom in" is across macOS: Command-plus (EXP-3). On a US keyboard that is Command-Shift-=;
    /// whether Command-= also reaches it is a **Verify** item (views.md §7.9), and no second binding is made for it.
    public static let deeper = KeyboardShortcut("+", modifiers: .command)

    /// One step shallower, as "zoom out" is across macOS: Command-minus (EXP-3).
    public static let shallower = KeyboardShortcut("-", modifiers: .command)
}
