// SPDX-License-Identifier: Apache-2.0

/// The Settings window's tabs, in order (E1 to E6). A tab is added with its first row, so none is ever empty.
public enum SettingsTab: Sendable, Hashable, CaseIterable {
    /// Opening at login, the appearance, and what Sight is (E1).
    case general

    /// The tab's name, which is also the window's title while it is open.
    public var title: String {
        switch self {
        case .general: SettingsText.general
        }
    }

    /// The SF Symbol over the tab's name.
    public var symbol: String {
        switch self {
        case .general: "gearshape"
        }
    }
}
