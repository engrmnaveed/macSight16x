// SPDX-License-Identifier: Apache-2.0

import AppKit
import Observation
import SightPresentation
import SightUI

/// Gives the app the appearance chosen in Settings (E1): the one place that sets it (docs/engineering/views.md §17.4).
///
/// It is the app's own appearance, which every window, panel and menu of Sight's takes. The menu bar item is a template
/// image and takes its color from the menu bar, whatever is set here (**Verify**).
@MainActor
final class AppAppearance {
    private let settings: AppSettings

    /// Follows the choice from now on, and gives it at once, before the first window is made.
    init(settings: AppSettings) {
        self.settings = settings
        follow()
    }

    private func follow() {
        let choice = withObservationTracking {
            settings.appearance
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        NSApplication.shared.appearance = Self.appearance(for: choice)
    }

    /// The system's appearance for a choice; `nil` follows macOS.
    private static func appearance(for choice: AppearanceChoice) -> NSAppearance? {
        switch choice {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
