// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// What the window around the hold prompt needs from the design (C1b): its width, and the name VoiceOver gives it.
public enum HoldWindow {
    /// The prompt's width, its ring included.
    public static let width = HoldLayout.width

    /// The name VoiceOver gives the window: the prompt's own, which names nothing of the hold.
    public static let accessibilityLabel = HoldPromptText.panel
}
