// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation

extension OpenWindows {
    /// The app's count of its windows, which sets the activation policy `WindowPresence` asks for: the one place that
    /// does. Going back to the menu bar only, Sight also stops being the active app, so its menu bar does not stay with
    /// no window behind it.
    static func ofTheApp() -> OpenWindows {
        OpenWindows { policy in
            switch policy {
            case .regular:
                NSApplication.shared.setActivationPolicy(.regular)
            case .accessory:
                NSApplication.shared.setActivationPolicy(.accessory)
                NSApplication.shared.deactivate()
            }
        }
    }
}
