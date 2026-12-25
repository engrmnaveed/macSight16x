// SPDX-License-Identifier: Apache-2.0

import AppKit
import Observation
import SightPresentation
import SightUI

/// The room that a display leaves to the Settings window (docs/engineering/views.md §17.4): how high its tabs may be,
/// one limit for all of them, and where the window goes so that all of it is in view.
@MainActor
@Observable
final class SettingsRoom {
    /// The most height a tab takes before it scrolls. The tabs that are open follow it.
    private(set) var tabLimit = SettingsLayout.tallestTab

    /// The part of the display with a window on it that macOS leaves to windows, or `nil` with none to measure.
    @ObservationIgnored private let display: @MainActor (NSWindow) -> CGRect?

    /// Makes the room, over the Mac's own displays or over one that a test makes up.
    init(display: @escaping @MainActor (NSWindow) -> CGRect? = { ($0.screen ?? .main)?.visibleFrame }) {
        self.display = display
    }

    /// Takes the limit from the display the window is on, less the window's own title and tabs.
    func measure(_ window: NSWindow) {
        let overTab = window.frame.height - window.contentLayoutRect.height
        let limit = SettingsPlacement.tabLimit(in: display(window), overTab: overTab)
        if limit != tabLimit {
            tabLimit = limit
        }
    }

    /// The frame that a window is to have in place of one that goes out of view.
    func inView(_ frame: CGRect, of window: NSWindow) -> CGRect {
        SettingsPlacement.inView(frame, of: display(window))
    }
}

/// The Settings window. When its size changes, as when another tab opens, AppKit keeps its top where it is and lets it
/// grow downward, under the Dock or off the display. This window then goes up as far as it has to, and no further.
///
/// A person who drags it goes past this: AppKit moves the window itself then.
final class SettingsWindow: SightWindow {
    /// What says where the window has room.
    var room: SettingsRoom?

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(room?.inView(frameRect, of: self) ?? frameRect, display: flag)
    }
}
