// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightUI

/// What the display leaves to the Settings window (docs/engineering/views.md §17.4): how high a tab may be before it
/// scrolls, and where the window goes when a higher tab opens.
///
/// A display is given as the part of it that macOS leaves to windows, its visible frame, in screen coordinates as
/// AppKit gives them: y goes up. It is `nil` where there is none to measure.
public enum SettingsPlacement {
    /// The most height a tab takes: `SettingsLayout.tallestTab`, or less where the display has less.
    ///
    /// - Parameters:
    ///   - display: The display the window is on.
    ///   - overTab: The height of the window over its tab: its title and the row of tabs.
    public static func tabLimit(in display: CGRect?, overTab: CGFloat) -> CGFloat {
        guard let display else { return SettingsLayout.tallestTab }
        return min(SettingsLayout.tallestTab, max((display.height - overTab).rounded(.down), 0))
    }

    /// The window's frame, all of it in view: moved up as far as it goes too low, and otherwise where it is. One that
    /// is higher than the display has its title and tabs in view.
    public static func inView(_ window: CGRect, of display: CGRect?) -> CGRect {
        guard let display else { return window }
        let bottom = min(max(window.minY, display.minY), display.maxY - window.height)
        return CGRect(origin: CGPoint(x: window.minX, y: bottom), size: window.size)
    }
}
