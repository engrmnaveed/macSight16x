// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation

extension GlanceScreen {
    /// A display as it stands now.
    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visibleFrame: screen.visibleFrame)
    }
}
