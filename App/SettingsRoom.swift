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
/// A frame that gives it another place and no other size is taken as it is: that is a person, macOS or another program
/// putting the window somewhere, on this display or on another.
final class SettingsWindow: SightWindow {
    /// What says where the window has room.
    var room: SettingsRoom?

    /// The last frame that was asked for with another size, and the one the window got for it.
    private var fitted: (asked: CGRect, given: CGRect)?

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        // The same frame asked for once more, while the window stands where it was put for it, is no new place.
        let isAskedAgain = fitted.map { $0 == (frameRect, frame) } ?? false
        guard let room, frameRect.size != frame.size || isAskedAgain else {
            super.setFrame(frameRect, display: flag)
            return
        }
        let inView = room.inView(frameRect, of: self)
        fitted = (asked: frameRect, given: inView)
        super.setFrame(inView, display: flag)
    }
}
