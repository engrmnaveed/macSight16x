// SPDX-License-Identifier: Apache-2.0

/// What the row "Open 16x Sight at login" shows (E1): its switch and the line under its name.
///
/// It is worked out from what macOS says (`LoginItemModel` in `SightPresentation`), never from a setting of Sight's.
public struct LoginItemRow: Sendable, Hashable {
    /// The line under the row's name.
    public enum Line: Sendable, Hashable, CaseIterable {
        /// What opening at login does.
        case caption
        /// Sight is off in the login items of System Settings.
        case offInSystemSettings
        /// The switch was turned on, and macOS still says that Sight does not open at login.
        case notAdded
        /// The switch was turned off, and macOS still says that Sight opens at login.
        case notRemoved
        /// Sight runs from a place that does not last, such as a disk image.
        case moveToApplications
        /// Demo mode, which changes nothing on this Mac.
        case demoMode
    }

    /// Whether the switch is on.
    public let isOn: Bool

    /// Whether the switch can be used.
    public let canChange: Bool

    /// The line under the row's name.
    public let line: Line

    /// Makes a row.
    public init(isOn: Bool, canChange: Bool, line: Line) {
        self.isOn = isOn
        self.canChange = canChange
        self.line = line
    }

    /// The line's words, which VoiceOver also says by itself when macOS did not follow the switch.
    public var words: String {
        SettingsText.loginItem(line)
    }

    /// Whether the button that opens System Settings at the login items stands beside the line.
    public var offersLoginItems: Bool {
        switch line {
        case .offInSystemSettings, .notAdded, .notRemoved: true
        case .caption, .moveToApplications, .demoMode: false
        }
    }
}
