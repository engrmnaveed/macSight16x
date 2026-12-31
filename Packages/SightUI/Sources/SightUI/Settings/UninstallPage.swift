// SPDX-License-Identifier: Apache-2.0

/// The only row of Advanced in 1.0 (E6).
public struct UninstallRow: Sendable, Hashable {
    let heading: String
    let title: String
    let caption: String
    let button: String

    /// Makes the row, with the button that asks the question.
    public init(heading: String, title: String, caption: String, button: String) {
        self.heading = heading
        self.title = title
        self.caption = caption
        self.button = button
    }
}

/// Only Cancel gets either key in a question.
public enum UninstallButtonStyle: Sendable, Hashable {
    case delete, plain, cancel, prominent
}

/// One presentation of the uninstall, from the question to the last window. All words are ready before drawing.
public struct UninstallPage<Action: Sendable & Hashable>: Sendable, Hashable {
    /// Each choice in the question says what follows from it.
    public struct Button: Sendable, Hashable {
        let label: String
        let action: Action
        let style: UninstallButtonStyle
        let consequence: String?
        let enabled: Bool

        /// Makes a button. A choice that isn't offered is still drawn in full.
        public init(
            _ label: String, action: Action, style: UninstallButtonStyle,
            consequence: String? = nil, enabled: Bool = true
        ) {
            self.label = label
            self.action = action
            self.style = style
            self.consequence = consequence
            self.enabled = enabled
        }
    }

    let title: String?
    let lines: [String]
    let paths: [String]
    let caption: String?
    let buttons: [Button]
    let dismiss: Action?

    /// A sheet that goes away by itself sends `dismiss`. The last window has no sheet.
    public init(
        title: String?, lines: [String] = [], paths: [String] = [], caption: String? = nil,
        buttons: [Button], dismiss: Action?
    ) {
        self.title = title
        self.lines = lines
        self.paths = paths
        self.caption = caption
        self.buttons = buttons
        self.dismiss = dismiss
    }
}
