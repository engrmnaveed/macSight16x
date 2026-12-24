// SPDX-License-Identifier: Apache-2.0

/// What the card for updates in Settings shows (E1; docs/engineering/views.md §19.7), as values and whole sentences:
/// the switch for automatic checks, and the version that runs with what is known of a newer one.
public struct UpdateSettings: Sendable, Hashable {
    /// The switch, with the line under its name.
    public struct Switch: Sendable, Hashable {
        let label: String
        let line: String
        let isOn: Bool
        let canChange: Bool

        /// Makes the switch. `line` says what a check sends.
        public init(label: String, line: String, isOn: Bool, canChange: Bool) {
            self.label = label
            self.line = line
            self.isOn = isOn
            self.canChange = canChange
        }
    }

    /// What can be pressed at the end of the version's row.
    public struct Button: Sendable, Hashable {
        let title: String
        let isEnabled: Bool

        /// Makes the button.
        public init(title: String, isEnabled: Bool) {
            self.title = title
            self.isEnabled = isEnabled
        }
    }

    let automatic: Switch?
    let version: String
    let line: String
    let button: Button?

    /// Makes the card. A copy that cannot be updated from inside has neither the switch nor a button, and its line says
    /// why.
    public init(automatic: Switch?, version: String, line: String, button: Button?) {
        self.automatic = automatic
        self.version = version
        self.line = line
        self.button = button
    }
}
