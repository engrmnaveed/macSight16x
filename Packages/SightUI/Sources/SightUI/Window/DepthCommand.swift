// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The View menu's two depth items, which the app places in its menu bar while the main window is open (EXP-3): one
/// step deeper, Command-plus, and one step shallower, Command-minus. Each acts on the current section of the window's
/// state, whichever section that is, and is unavailable at the end of the range the section offers. The words are
/// proposals (views.md §7.9).
@MainActor
public enum DepthCommand: CaseIterable, Sendable {
    /// "Show More Detail", Command-plus.
    case deeper
    /// "Show Less Detail", Command-minus.
    case shallower

    /// The menu item's words, plain text: the item has no image.
    public var title: String {
        switch self {
        case .deeper: WindowText.showMoreDetail
        case .shallower: WindowText.showLessDetail
        }
    }

    /// The key the item answers.
    public var shortcut: KeyboardShortcut {
        switch self {
        case .deeper: WindowKeys.deeper
        case .shallower: WindowKeys.shallower
        }
    }

    /// Whether the state's current section has a step to take in this direction.
    public func isEnabled(in state: MainWindowState) -> Bool {
        switch self {
        case .deeper: state.canDeepen
        case .shallower: state.canShallow
        }
    }

    /// Takes the step in the state's current section. At the end of the range nothing changes.
    public func perform(in state: MainWindowState) {
        switch self {
        case .deeper: state.deepen()
        case .shallower: state.shallow()
        }
    }
}
