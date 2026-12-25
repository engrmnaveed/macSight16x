// SPDX-License-Identifier: Apache-2.0

/// The Settings window's tabs, in order (E1 to E6). A tab is added with its first row, so none is ever empty.
public enum SettingsTab: Sendable, Hashable, CaseIterable {
    /// Opening at login, the appearance, and what Sight is (E1).
    case general
    /// The meter: its rows, and how often it changes (E2).
    case menuBar
    /// How long things are kept, deleting what was recorded, the apps treated as browsers, and what leaves this Mac
    /// (E5).
    case privacyAndData

    /// The tabs there are, in their order. Privacy and data is demo mode's alone: in live mode nothing can be deleted
    /// yet and there is no list of browsers (docs/engineering/views.md §20.7).
    public static func shown(isDemo: Bool) -> [SettingsTab] {
        isDemo ? allCases : [.general, .menuBar]
    }

    /// The tab's name, which is also the window's title while it is open.
    public var title: String {
        switch self {
        case .general: SettingsText.general
        case .menuBar: SettingsText.menuBar
        case .privacyAndData: SettingsText.privacyAndData
        }
    }

    /// The SF Symbol over the tab's name.
    public var symbol: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .privacyAndData: "hand.raised"
        }
    }
}
